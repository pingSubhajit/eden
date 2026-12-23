import EdenCore
import Foundation
import LocalAuthentication
import Observation
import Testing
import WebKit
@testable import Eden

/// The browser's tabs, what is written between launches, and where typed
/// text goes. Runs in a test world of its own (EDEN_PROBE in the scheme), so
/// no page is loaded and nothing of the app's own is touched.
@MainActor
struct BrowserTests {
    private let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eden-browser-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    @Test func theNextPageKeepsItsOverlapAtTheEndOfAStackClose() {
        let layout = StackLayout(width: 272, margin: 64, viewport: 400)
        let drive = layout.left(3, standing: 2, count: 5, grid: true)
        #expect(drive < 64 + 272)
        #expect(layout.neighbour(at: drive, right: true, fold: 1, reduced: false) == drive)
        let parked = layout.neighbour(at: drive, right: true, fold: 0, reduced: false)
        #expect(parked < 400 && parked > 336)
        #expect(layout.neighbour(at: drive, right: true, fold: 0, reduced: false, peek: false) > 400)
        #expect(StackLayout.nameOpacity(-1) == 0)
        #expect(StackLayout.nameOpacity(0) == 1)
        let half = layout.neighbour(at: drive, right: true, fold: 0.5, reduced: false)
        #expect(drive < half && half < parked)
        #expect(layout.neighbour(at: drive, right: true, fold: 0.5, reduced: true) == drive)
        #expect(layout.left(4, standing: 4, count: 5, grid: true) == 64)
    }

    @Test func scrollingOnlyVisitsTheVisibleWindow() {
        #expect(StackLayout.window(count: 0, standing: 0).isEmpty)
        #expect(StackLayout.window(count: 10_000, standing: 400) == 397..<402)
        #expect(StackLayout.window(count: 10_000, standing: -0.1) == 0..<2)
        #expect(StackLayout.window(count: 10_000, standing: 9_999.2).upperBound == 10_000)
    }

    @Test func foldedStackKeepsTheSelectedPageAtFullSize() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        #expect(StackSlots([], front: nil).front == nil)
        #expect(StackSlots([a], front: nil).backs.isEmpty)
        #expect(StackSlots([a, b, c], front: nil).backs == [c, b])
        #expect(StackSlots([a, b, c], front: c).backs == [a, b])
        let slots = StackSlots([a, b, c, d], front: b)
        #expect(slots.backs == [a, c])
        let page = CGRect(x: 210, y: 60, width: 260, height: 520)
        #expect(slots.frame(for: b, behind: page) == page)
        let near = slots.frame(for: c, behind: page)
        let far = slots.frame(for: a, behind: page)
        #expect(far.maxY > near.maxY && near.maxY > page.maxY)
        #expect(far.width < near.width && near.width < page.width)
        // A nested group occupies one slot until the device opens.
        #expect(slots.frame(for: a, behind: page, spread: 0) == page)
        #expect(slots.frame(for: c, behind: page, spread: 0) == page)
        let half = slots.frame(for: c, behind: page, spread: 0.5)
        #expect(half.maxY > page.maxY && half.maxY < near.maxY)
    }

    @Test func aPageClearsTheFrontBeforePassingOverIt() {
        let width: CGFloat = 260
        func separation(_ progress: CGFloat) -> CGFloat {
            StackSlots.separation(folded: progress, width: width, tucked: 6, spread: 228)
        }
        #expect(separation(1) == 6)
        #expect(separation(0) == 228)
        for offset: CGFloat in [-0.01, 0, 0.01] {
            #expect(separation(StackSlots.crossing + offset) > width)
        }
    }

    private func browser(session: URL? = nil, settings: Settings? = nil) -> Browser {
        let defaults = freshDefaults()
        return Browser(history: History(file: "history-\(UUID().uuidString).json", read: { _ in nil }),
                       bookmarks: BookmarkStore(file: folder.appendingPathComponent("bookmarks-\(UUID().uuidString).json")),
                       settings: settings ?? Settings(store: defaults),
                       library: SpaceLibrary(file: nil, store: defaults), pins: PinStore(file: nil, store: defaults),
                       stores: WebsiteStores(settings: defaults),
                       downloads: Downloads(privateFolder: folder.appendingPathComponent("private")),
                       pictures: CardPictures(fronts: .own(in: folder)),
                       icons: SiteIcons(folder: folder.appendingPathComponent("icons")), sessionFile: session)
    }

    @Test func onlyNormalVisitsKeepThisDevicesOriginBeforeSyncStarts() throws {
        let app = browser()
        let sync = Syncing(browser: app)
        app.sync = sync
        app.newTab(url: a).finishedPage(a, title: "A")
        app.newTab(private: true).finishedPage(b, title: "B")
        let rows = app.history.timeline()
        #expect(rows.map(\.url) == [a])
        let visit = try #require(rows.first)
        #expect(visit.id.origin == History.Origin(id: sync.device, kind: .here))
        #expect(visit.remote(from: sync.device) == nil)
    }

    @Test func historyTabIsReusedAndStaysOutOfTheSession() throws {
        let app = browser()
        let url = try #require(URL(string: "https://example.org/article"))
        let original = app.newTab(url: url)
        app.showHistory(onPad: true)
        let tab = try #require(app.active)
        let state = try #require(tab.historyPage)
        #expect(state.device == nil)
        state.device = "tablet"
        state.query = "read"
        app.select(original)
        app.showHistory(onPad: true)
        #expect(app.active === tab)
        #expect(app.active?.historyPage?.query == "read")
        #expect(app.active?.historyPage?.device == "tablet")
        #expect(app.session(of: app.spaceID).tabs.map(\.url) == [url.absoluteString])
        app.openFromHistory(url, state: state)
        #expect(app.active?.canGoBack == true)
        #expect(original.url == url)
        #expect(tab.historyPage === state)
        tab.load(url)
        #expect(tab.historyPage == nil)
    }

    @Test func firstGuidesStayBehindAnIncomingLinkAndRestoreWithIt() throws {
        let file = folder.appendingPathComponent("welcome.json")
        let app = browser(session: file)
        let url = try #require(URL(string: "https://example.org/article"))
        app.openExternal(url)
        app.openFieldGuide(inFront: false)
        #expect(app.active?.url == url)
        #expect(app.tabs.map(\.url) == [url, FieldGuide.train.url, FieldGuide.devices.url])
        app.flush()
        let restored = browser(session: file)
        #expect(restored.active?.url == url)
        #expect(restored.tabs.map(\.url) == app.tabs.map(\.url))
    }

    @Test func aSyncedWelcomeIsKnownEvenWithNoTabs() {
        let app = browser()
        let sync = Syncing(browser: app)
        let scope = AppScope(syncing: sync, browser: app)
        let live = [FirstRun.completion: "true"]
        scope.settled(live)
        #expect(sync.setupKnown)
        #expect(sync.otherTabs.isEmpty)
        #expect(FirstRun.known(scope.snapshot(agreed: live)))
        sync.turnOff()
        #expect(!sync.setupKnown)
    }

    @Test func settingsSearchUsesTheSameRowsAndAllWords() {
        let rows = SettingGroup.all.flatMap(\.rows).map(\.id)
        #expect(Set(rows) == Set(PhoneSetting.allCases))
        #expect(rows.count == PhoneSetting.allCases.count)
        #expect(SettingGroup.groups(on: nil, matching: "private \(Unlocking.here.name)").flatMap(\.rows).map(\.id) == [.lock])
        #expect(SettingGroup.groups(on: nil, matching: "reload").flatMap(\.rows).map(\.id) == [.reload])
        #expect(SettingGroup.groups(on: .tabs, matching: "camera").isEmpty)
    }

    @Test func settingsNameTheDeviceTheyAreOn() {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let (name, other) = pad ? ("iPad", "iPhone") : ("iPhone", "iPad")
        #expect(DeviceTabs.Kind.here == (pad ? .ipad : .iphone))
        #expect(Downloads.place == "On My \(name) › Eden › Downloads")
        let named = SettingGroup.groups(on: nil, matching: "this \(name)").flatMap(\.rows).map(\.id)
        #expect(Set(named) == [.downloads, .filters, .pictures, .version])
        #expect(SettingGroup.groups(on: nil, matching: other).isEmpty)
    }

    @Test func theLockNamesWhatTheDeviceUnlocksWith() throws {
        #expect([LABiometryType.faceID, .touchID, .none].map { Unlocking($0).name } == ["Face ID", "Touch ID", "passcode"])
        let line = try #require(SettingGroup.all.flatMap(\.rows).first { $0.id == .lock })
        #expect(line.title == "Lock with \(Unlocking.here.name)" && line.icon == Unlocking.here.symbol)
        let others = ["Face ID", "Touch ID"].filter { $0 != Unlocking.here.name }
        for name in others { #expect(SettingGroup.groups(on: nil, matching: name).isEmpty) }
    }

    @Test func onlyASmallWindowWithPrivateTabsLocksWhenLeftAlone() {
        let browser = browser()
        browser.settings.phone.lockPrivate = true
        browser.windowButtons = 42
        #expect(!browser.locksWhenIdle, "nothing private open")
        browser.newTab(url: a, private: true)
        #expect(browser.locksWhenIdle)
        browser.windowButtons = 0
        #expect(!browser.locksWhenIdle, "a full window locks as it is left")
        browser.windowButtons = 42
        browser.settings.phone.lockPrivate = false
        #expect(!browser.locksWhenIdle)
        browser.settings.phone.lockPrivate = true
        browser.protectPrivateTabs()
        #expect(browser.privateLocked && !browser.locksWhenIdle)
    }

    @Test func aPageCannotHoldTheIdleLockOffByItself() async throws {
        let browser = browser()
        let tab = browser.newTab(private: true)
        tab.restore(url: a, title: "A")
        let view = tab.webView
        view.loadHTMLString("<title>Form</title><input><video></video>", baseURL: a)
        for _ in 0..<300 where view.isLoading || view.title != "Form" { try await Task.sleep(for: .milliseconds(10)) }
        try #require(view.title == "Form")
        let before = browser.idle.used
        let wrote = await tab.ask("""
            (() => {
              const field = document.querySelector('input');
              field.focus();
              field.dispatchEvent(new KeyboardEvent('keydown', { key: 'a', bubbles: true }));
              document.querySelector('video').dispatchEvent(new Event('timeupdate'));
              document.execCommand('insertText', false, 'words');
              return field.value;
            })()
            """) as? String
        #expect(wrote == "words", "the page can type to itself")
        try await Task.sleep(for: .milliseconds(300))
        #expect(browser.idle.used == before, "and it isn't use")
    }

    /// A site's silent video used to show its tab as muted, and Unmute then
    /// turned its sound on.
    @Test func onlyWhatIsHeardOrMutedByHandShowsInItsTab() async throws {
        let browser = browser(), tab = browser.newTab()
        // In a window, without which nothing plays.
        let stage = try #require(CardPictures.shared.stageInWindow())
        stage.addSubview(tab.webView)
        tab.webView.frame = stage.bounds
        defer {
            tab.webView.removeFromSuperview()
            browser.close(tab)
        }
        // A second of 8-bit silence, which has a soundtrack all the same.
        func bytes(_ value: Int, _ count: Int) -> [UInt8] { (0..<count).map { UInt8(value >> (8 * $0) & 255) } }
        let head = Array("RIFF".utf8) + bytes(8036, 4) + Array("WAVEfmt ".utf8) + bytes(16, 4) + bytes(1, 2) + bytes(1, 2)
        let wav = head + bytes(8000, 4) + bytes(8000, 4) + bytes(1, 2) + bytes(8, 2) + Array("data".utf8) + bytes(8000, 4)
            + [UInt8](repeating: 128, count: 8000)
        let source = "src='data:audio/wav;base64,\(Data(wav).base64EncodedString())'"
        tab.webView.loadHTMLString("<title>In</title><audio muted loop \(source)></audio><audio loop \(source)></audio>",
                                   baseURL: a)
        for _ in 0..<300 where tab.title != "In" || tab.isLoading { try await Task.sleep(for: .milliseconds(10)) }
        try #require(tab.title == "In" && !tab.isLoading)
        // Among the browser's tabs, which a blank one isn't yet.
        browser.admitDestination(tab)
        try #require(browser.tabs.contains { $0 === tab })
        func become(_ state: Bool?) async throws {
            for _ in 0..<500 where tab.mediaMuted != state { try await Task.sleep(for: .milliseconds(10)) }
            try #require(tab.mediaMuted == state)
        }
        func ask(_ question: String) async -> Bool {
            await tab.ask("(([site, song]) => \(question))(document.querySelectorAll('audio'))") as? Bool == true
        }

        #expect(await ask("(site.play(), true)"))
        for _ in 0..<500 where await !ask("site.currentTime > 0.3") { try await Task.sleep(for: .milliseconds(10)) }
        try #require(await ask("site.currentTime > 0.3"))
        #expect(tab.mediaMuted == nil, "the site plays it in silence")

        #expect(await ask("(song.play(), true)"))
        try await become(false)
        tab.toggleMuted()
        try await become(true)
        #expect(await ask("song.muted && !song.paused"))
        #expect(await ask("(song.pause(), true)"))
        try await become(nil)
        #expect(await ask("(song.play(), true)"))
        try await become(true)
        tab.toggleMuted()
        try await become(false)
        #expect(await ask("!song.muted && site.muted"), "only what was muted by hand is heard again")
    }

    @Test func theIdleLockWaitsForUse() async throws {
        let patience = Duration.milliseconds(150)
        // How long nothing had been done each time it locked.
        var quiet: [Duration] = []
        weak var watched: IdleLock?
        let idle = IdleLock(patience: patience) {
            if let used = watched?.used { quiet.append(used.duration(to: .now)) }
        }
        watched = idle
        idle.watch(true)
        for _ in 0..<4 {
            idle.use()
            try await Task.sleep(for: patience / 3)
        }
        for _ in 0..<500 where quiet.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        // However slow the machine, never sooner than this after a use.
        #expect(try #require(quiet.first) >= patience)
        // Once, until watched again, and not once no longer watched.
        idle.watch(true)
        idle.watch(false)
        try await Task.sleep(for: patience * 3)
        #expect(quiet.count == 1)
    }

    @Test func olderSettingsStillKeepPrivateChoices() throws {
        let old = Data(#"{"lockPrivate":true,"sharePictures":false,"theme":"Retired"}"#.utf8)
        let choices = try JSONDecoder().decode(PhonePreferences.self, from: old)
        #expect(choices.lockPrivate && !choices.sharePictures)
        #expect(choices.theme == .system && choices.suggestions == nil)
    }

    @Test func phoneChoicesStayLocalAcrossLaunches() {
        let defaults = freshDefaults()
        let settings = Settings(store: defaults)
        let original = settings.syncItems
        settings.phone.collapseBar = false
        settings.phone.lockPrivate = true
        settings.phone.theme = .dark
        settings.phone.hiddenSites.insert("example.org")
        settings.phone.sharePictures = false
        #expect(Settings(store: defaults).phone == settings.phone)
        #expect(settings.syncItems == original)
    }

    @Test func onlyPlainWordsCanBeSuggestedUnlessSwitchedOff() {
        let browser = browser()
        let typing = Typing()
        typing.start(over: browser.active)
        typing.text = "  fern care  "
        #expect(typing.query(in: browser)?.words == "fern care")
        browser.settings.applySynced(["set:search.suggest": "false"])
        #expect(typing.query(in: browser) == nil)
        #expect(typing.offers(in: browser).first?.kind == .search)
        browser.settings.suggestions = true
        browser.settings.engine = .custom
        #expect(typing.query(in: browser) == nil)
        browser.settings.engine = .google
        #expect(typing.query(in: browser)?.words == "fern care")
        typing.text = "https://secret.example/document"
        #expect(typing.query(in: browser) == nil)
        typing.text = "fern care"
        _ = browser.newTab(private: true)
        #expect(typing.query(in: browser) == nil)
    }

    @Test func newTabPositionAlsoAppliesToTheDraftAndAgingKeepsTheSelectedPage() {
        let browser = browser()
        let first = browser.newTab(url: a)
        let second = browser.newTab(url: b)
        browser.select(first)
        browser.settings.phone.placement = .next
        let draft = browser.newTab()
        #expect(browser.go(c.absoluteString, in: draft))
        #expect(browser.tabs.map(\.id) == [first.id, draft.id, second.id])
        let later = Date().addingTimeInterval(3 * 86400)
        browser.expireInactiveTabs(now: later)
        #expect(browser.tabs.count == 3)
        browser.settings.phone.lifetime = .day
        browser.expireInactiveTabs(now: later)
        #expect(browser.tabs.map(\.id) == [draft.id])
    }

    @Test func lockAndCloseOnExitHandlePrivateDraftsAndPages() {
        let browser = browser()
        let ordinary = browser.newTab(url: a)
        let secret = browser.newTab(url: b, private: true)
        browser.settings.phone.lockPrivate = true
        browser.protectPrivateTabs()
        #expect(browser.privateLocked && browser.active === secret)
        browser.privateLocked = false
        browser.settings.phone.closePrivate = true
        _ = browser.newTab(private: true)
        browser.protectPrivateTabs()
        #expect(browser.active === ordinary)
        #expect(browser.privateTabs.isEmpty && browser.draft == nil)
        #expect(browser.recentlyClosed.isEmpty)
    }

    @Test func rangedClearRemovesRecentClosuresAndVisitsOnly() {
        let browser = browser()
        let old = Date().addingTimeInterval(-86400)
        browser.history.take(a, title: "Old", count: 1, last: old)
        browser.history.record(b, title: "New")
        browser.close(browser.newTab(url: b))
        browser.clearHistory(since: Date().addingTimeInterval(-60))
        #expect(browser.history.everything().map(\.url) == [a])
        #expect(browser.recentlyClosed.isEmpty && browser.closedHere[browser.spaceID]?.isEmpty == true)
    }

    @Test func externalLinksUseTheChosenSpaceAndForgetADeletedTarget() {
        let browser = browser()
        browser.settings.usesSpaces = true
        let work = browser.addSpace(named: "Work", sharesSignIns: false)
        browser.settings.phone.externalSpace = work.id
        browser.enter(Space.firstID)
        browser.openExternal(a)
        #expect(browser.active?.owner == .space(work.id))
        browser.deleteSpace(work.id)
        #expect(browser.settings.phone.externalSpace == nil)
        browser.openExternal(b)
        #expect(browser.active?.owner == .space(Space.firstID))
    }

    @Test func downloadLocationCannotEscapeDownloads() throws {
        let downloads = Downloads(folder: folder, privateFolder: folder.appendingPathComponent("private"))
        #expect(!Downloads.validFolder("../elsewhere"))
        #expect(!Downloads.validFolder(".hidden"))
        let place = try downloads.destination("Reading")
        let file = place.appendingPathComponent("paper.pdf")
        try Data("paper".utf8).write(to: file)
        downloads.refresh()
        #expect(downloads.ordinaryItems.contains { $0.file == file })
    }

    @Test func siteSearchIsExplicitAndKeepsTheQueryWhenRemoved() throws {
        let b = browser()
        let typing = Typing()
        typing.start(over: nil)
        typing.text = "wiki"
        let wiki = try #require(typing.suggestedSite)
        #expect(wiki.name == "Wikipedia")
        #expect(typing.offers(in: b).first?.url == b.destination(for: "wiki"))
        typing.scope(to: wiki)
        #expect(typing.offers(in: b).isEmpty)
        typing.text = "a.com/?x=1&y=2"
        let offer = try #require(typing.offers(in: b).first)
        #expect(offer.url.host()?.hasSuffix(".wikipedia.org") == true)
        #expect(URLComponents(url: offer.url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == typing.text)
        typing.removeScope()
        #expect(typing.text == "a.com/?x=1&y=2")
        #expect(typing.suggestedSite == nil)
        typing.text = "gh"
        #expect(typing.suggestedSite?.host == "github.com")
        typing.scope(to: wiki)
        typing.cancel()
        #expect(typing.site == nil)
    }

    /// The engine's suggestions come in above pages already listed.
    @Test func theKeysKeepTheirSuggestionAsOthersArrive() {
        let page = { (words: String) in
            Suggestion(key: words, title: words, url: URL(fileURLWithPath: "/" + words), kind: .visited)
        }
        let typing = Typing()
        typing.text = "fern"
        let listed = ["fern", "ferns", "fern care"].map(page)
        #expect(typing.marked(in: listed) == 0)
        typing.mark(by: 1, in: listed)
        typing.mark(by: 1, in: listed)
        typing.mark(by: 1, in: listed)
        #expect(typing.marked(in: listed) == 2, "no further than the last")
        let more = listed[..<2] + ["fern in a pot", "fern gully"].map(page) + listed[2...]
        #expect(typing.marked(in: Array(more)) == 4)
        #expect(typing.marked(in: [listed[0]]) == 0, "gone, so the first again")
        typing.mark(by: -4, in: Array(more))
        #expect(typing.marked(in: listed) == 0)
        typing.mark(by: 1, in: listed)
        typing.text = "fern c"
        #expect(typing.marked(in: listed) == 0, "and again with each letter")
        typing.mark(by: 1, in: [])
        #expect(typing.marked(in: []) == 0)
    }

    private func freshDefaults() -> UserDefaults {
        let name = "eden-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private let a = URL(string: "https://a.example/")!
    private let b = URL(string: "https://b.example/")!
    private let c = URL(string: "https://c.example/")!

    @Test func switchingFromADraftDatesBothRealPages() {
        let browser = browser()
        let first = browser.newTab(url: a)
        let second = browser.newTab(url: b)
        browser.settings.phone.lifetime = .day
        first.lastUsed = .distantPast
        second.lastUsed = .distantPast
        let before = Date()
        _ = browser.newTab()
        browser.select(first)
        #expect(first.lastUsed >= before)
        #expect(second.lastUsed >= before)
        browser.expireInactiveTabs()
        #expect(browser.tabs.count == 2)
    }

    @Test func desktopChoiceFollowsTheDefaultTextSizeUntilOverridden() {
        let browser = browser()
        let tab = browser.newTab(url: a)
        let host = "a.example"
        tab.setOptions(SiteOptions(desktop: true), for: host)
        browser.settings.phone.textSize = 150
        #expect(tab.textSize(for: host) == 150)
        tab.setOptions(SiteOptions(percent: 100, desktop: true), for: host)
        #expect(tab.textSize(for: host) == 100)
        tab.setOptions(SiteOptions(desktop: true), for: host)
        browser.settings.phone.textSize = 125
        #expect(tab.textSize(for: host) == 125)
        #expect(tab.options(for: host).desktop == true)
    }

    @Test func siteOptionsStayOnTheirHostAndPrivateChangesStayInTheirTab() {
        let defaults = freshDefaults()
        let browser = browser(settings: Settings(store: defaults))
        let normal = browser.newTab(url: a)
        let large = SiteOptions(percent: 150, desktop: true)
        normal.setOptions(large, for: "a.example")
        #expect(normal.options(for: "b.example") == SiteOptions())
        let secret = browser.newTab(url: a, private: true)
        #expect(secret.options(for: "a.example") == SiteOptions())
        secret.setOptions(SiteOptions(percent: 85), for: "a.example")
        #expect(secret.options(for: "a.example").percent == 85)
        browser.close(secret)
        #expect(browser.newTab(url: a, private: true).options(for: "a.example") == SiteOptions())
        #expect(Settings(store: defaults).sites == ["a.example": large])
        normal.setOptions(SiteOptions(), for: "a.example")
        #expect(Settings(store: defaults).sites.isEmpty)
    }

    @Test func textSizeWorksOnARestrictedPageAndOnlyOnTheMatchingDocument() async throws {
        let browser = browser()
        let tab = browser.newTab(private: true)
        tab.restore(url: a, title: "A")
        let view = tab.webView
        view.loadHTMLString("""
            <style>body { -webkit-text-size-adjust: 100%; }</style>
            <meta http-equiv="Content-Security-Policy" content="style-src 'none'">
            <title>Restricted</title><p>Reading</p>
            """, baseURL: a)
        for _ in 0..<300 where view.isLoading || view.title != "Restricted" {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(view.title == "Restricted")
        let script = "getComputedStyle(document.body).webkitTextSizeAdjust"
        tab.setOptions(SiteOptions(percent: 150), for: "a.example")
        let adjusted = await tab.ask(script) as? String
        #expect(adjusted == "150%")
        let filter = "getComputedStyle(document.documentElement).filter"
        browser.settings.phone.darkPages = true
        tab.applyPageStyle()
        let dark = await tab.ask(filter) as? String
        #expect(dark?.contains("invert") == true)
        browser.settings.phone.darkPages = false
        tab.applyPageStyle()
        let restored = await tab.ask(filter) as? String
        #expect(restored == "none")
        // The bar has the next address but WebKit still shows the old page.
        tab.restore(url: b, title: "B")
        #expect(!tab.canChangeMode)
        tab.setOptions(SiteOptions(desktop: true), for: "b.example")
        #expect(tab.options(for: "b.example").desktop == nil)
        #expect(view.url == a)
        tab.setOptions(SiteOptions(percent: 85), for: "b.example")
        let unchanged = await tab.ask(script) as? String
        #expect(unchanged == "150%")
    }

    @Test func darkWebsitesKeepsOtherPhoneChoices() throws {
        let defaults = freshDefaults()
        #expect(Settings(store: defaults).phone.darkPages == false)
        let saved = Data(#"{"darkPages":true,"lockPrivate":true}"#.utf8)
        defaults.set(saved, forKey: "phone.options")
        let settings = Settings(store: defaults)
        #expect(settings.phone.darkPages)
        settings.phone.darkPages = false
        #expect(Settings(store: defaults).phone.darkPages == false)
        let data = try #require(defaults.data(forKey: "phone.options"))
        let values = try JSONDecoder().decode(PhonePreferences.self, from: data)
        #expect(values.lockPrivate)
    }

    @Test func theClockFollowsTheAppliedFilterAcrossNavigations() async throws {
        let browser = browser()
        browser.settings.phone.darkPages = true
        let tab = browser.newTab(private: true)
        tab.restore(url: a, title: "A")
        let view = tab.webView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 760)

        func show(_ title: String, background: String, header: String) async throws {
            view.loadHTMLString("""
                <meta name="viewport" content="width=device-width">
                <meta name="theme-color" content="white">
                <title>\(title)</title>
                <style>body { margin: 0; background: \(background) }
                header { background: \(header); height: 80px }</style>
                <header>Top</header>
                """, baseURL: a)
            for _ in 0..<300 where view.isLoading || view.title != title {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(view.title == title)
        }

        // A light blue header stays blue after CSS inverts the page
        // and rotates its hue. The page's theme colour is still white.
        try await show("Light", background: "white", header: "rgb(200, 220, 240)")
        let filter = "getComputedStyle(document.documentElement).filter"
        let applied = await tab.ask(filter) as? String
        #expect(applied?.contains("invert") == true)
        #expect(tab.isLight == false)
        #expect(tab.clockIsLight == false)
        let tint = try #require(tab.behindClock)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 0
        #expect(tint.getRed(&r, green: &g, blue: &b, alpha: &alpha))
        #expect(abs(r * 255 - 20.64) < 1 && abs(g * 255 - 40.64) < 1 && abs(b * 255 - 60.64) < 1)

        // The preference stays on, but the next page needs no filter.
        try await show("Dark", background: "#111", header: "#234")
        let native = await tab.ask(filter) as? String
        #expect(native == "none")
        #expect(tab.behindClock == Tab.colour(css: "rgb(34, 51, 68)"))
        #expect(tab.clockIsLight == false)
    }

    @Test func onlyPagesAskingForCoverDrawUnderTheClock() async throws {
        let browser = browser()
        browser.pagesReachClock = true
        let tab = browser.newTab(private: true)
        tab.restore(url: a, title: "A")
        let view = tab.webView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 760)

        for fit in ["cover", "contain", "covering", "cover", "auto"] {
            view.loadHTMLString("""
                <meta name="viewport" content="width=device-width, viewport-fit = \(fit)">
                <title>\(fit)</title>
                <style>body { margin: 0; padding-top: env(safe-area-inset-top); background: #123 }</style>
                """, baseURL: a)
            for _ in 0..<300 where view.isLoading || view.title != fit || tab.clockIsLight != false
                || tab.drawsUnderClock != (fit == "cover") {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(view.title == fit)
            #expect(tab.drawsUnderClock == (fit == "cover"))
            #expect((tab.behindClock == nil) == (fit == "cover"))
            #expect(tab.clockIsLight == false)
        }
    }

    @Test func pagesLeavingNoRoomForTheClockStartBelowIt() async throws {
        let browser = browser()
        browser.pagesReachClock = true
        let tab = browser.newTab(private: true)
        tab.restore(url: a, title: "A")
        let view = tab.webView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 760)
        let room = "header { padding-top: env(safe-area-inset-top) }"

        func show(_ title: String, _ styles: String, header: String = "") async throws {
            view.loadHTMLString("""
                <meta name="viewport" content="width=device-width, viewport-fit=cover">
                <title>\(title)</title><style>body { margin: 0 } \(styles)</style>
                <header style="background: #123; height: 64px; \(header)">Top</header>
                """, baseURL: a)
            for _ in 0..<300 where view.isLoading || view.title != title || tab.clockIsLight != false {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(view.title == title)
        }

        // No room at all, only at the foot, only where it doesn't apply, and
        // in a property of the page's own that is never set.
        for (title, styles, header) in [("None", "", ""),
                                        ("Foot", "footer { padding-bottom: env(safe-area-inset-bottom) }", ""),
                                        ("App", "@media (display-mode: standalone) { \(room) }", ""),
                                        ("Unsupported", "@supports (display: unknown) { \(room) }", ""),
                                        ("Own", "", "padding-top: var(--safe-area-inset-top, 0px)")] {
            try await show(title, styles, header: header)
            tab.applyPageStyle()
            _ = await tab.ask("0")
            #expect(!tab.drawsUnderClock, "\(title)")
            #expect(tab.behindClock == Tab.colour(css: "rgb(17, 34, 51)"), "\(title)")
        }
        for (title, styles) in [("Media", "@media (min-width: 1px) { \(room) }"),
                                ("Supports", "@supports (color: red) { @layer top { \(room) } }"),
                                ("Nested", "body { \(room) }")] {
            try await show(title, styles)
            for _ in 0..<200 where !tab.drawsUnderClock { try await Task.sleep(for: .milliseconds(10)) }
            #expect(tab.drawsUnderClock, "\(title)")
        }
        try await show("Inline", "", header: "padding-top: env(safe-area-inset-top)")
        for _ in 0..<200 where !tab.drawsUnderClock { try await Task.sleep(for: .milliseconds(10)) }
        #expect(tab.drawsUnderClock)

        // Room made later, in a sheet already read, counts from then on, even
        // once it has gone.
        let adopt = """
            globalThis.sheet = new CSSStyleSheet();
            sheet.replaceSync('p { color: red } @media all {}');
            document.adoptedStyleSheets = [sheet];
            """
        for change in ["sheet.replaceSync('\(room) @media all {}')", "sheet.cssRules[1].insertRule('\(room)')"] {
            try await show("Later", "")
            for (step, covers) in [(adopt, false), (change, true), ("document.adoptedStyleSheets = []", true)] {
                _ = await tab.ask(step + "; 0")
                tab.applyPageStyle()
                _ = await tab.ask("0")
                #expect(tab.drawsUnderClock == covers, "\(step)")
            }
        }
        try await show("Next", "")
        tab.applyPageStyle()
        _ = await tab.ask("0")
        #expect(!tab.drawsUnderClock)
    }

    @Test func aFullScreenPictureCanOpenAndRecedeBehindTheClock() async throws {
        let browser = browser()
        browser.pagesReachClock = true
        let tab = browser.newTab(private: true)
        tab.restore(url: a, title: "A")
        let stage = try #require(CardPictures.shared.stageInWindow())
        let view = tab.webView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 760)
        stage.addSubview(view)
        defer { view.removeFromSuperview() }
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.verticalScrollIndicatorInsets.top = 60
        view.loadHTMLString("""
            <!doctype html>
            <meta name="viewport" content="width=device-width, viewport-fit=cover">
            <style>
              body { margin: 0; background: white; height: 300vh; padding-top: env(safe-area-inset-top) }
              main { position: fixed; inset: 0 }
              canvas { width: 100%; height: 100%; pointer-events: none; background: #30493d }
            </style>
            <main><canvas aria-hidden="true"></canvas></main>
            """, baseURL: a)
        for _ in 0..<300 where view.isLoading || !tab.pictureUnderClock {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(tab.pictureUnderClock)
        #expect(tab.clockIsLight == false)
        view.scrollView.contentOffset.y = 120
        for (top, open) in [(160, false), (10, true), (160, false), (0, true)] {
            _ = await tab.ask("document.querySelector('main').style.top = '\(top)px'")
            for _ in 0..<200 where tab.pictureUnderClock != open {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(tab.pictureUnderClock == open)
            #expect(tab.clockIsLight == !open)
            #expect(tab.drawsUnderClock)
        }

        // A panel can cover just the clock or the battery without moving the page.
        for (side, x) in [("left", 0.08), ("right", 0.92)] {
            _ = await tab.ask("""
                document.body.insertAdjacentHTML('beforeend',
                  '<section style="position:fixed;z-index:1;top:0;bottom:0;\(side):0;width:12%;overflow:auto">' +
                  '<div style="height:300vh">Text</div></section>')
                """)
            let covered = await tab.ask("document.elementFromPoint(innerWidth * \(x), 30)?.tagName")
            try #require(covered as? String == "DIV")
            for _ in 0..<200 where tab.pictureUnderClock {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(!tab.pictureUnderClock)
            #expect(tab.clockIsLight == true)
            _ = await tab.ask("""
                document.querySelector('section').animate(
                  [{ transform: 'translateY(0)' }, { transform: 'translateY(100%)' }],
                  { duration: 350, fill: 'forwards' })
                """)
            for _ in 0..<200 where !tab.pictureUnderClock {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(tab.pictureUnderClock)
            _ = await tab.ask("document.querySelector('section').remove()")
        }
    }

    @Test func aPictureIsKnownByWhatItDraws() async throws {
        let browser = browser()
        browser.pagesReachClock = true
        let tab = browser.newTab(private: true)
        tab.restore(url: a, title: "A")
        let stage = try #require(CardPictures.shared.stageInWindow())
        let view = tab.webView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 760)
        stage.addSubview(view)
        defer { view.removeFromSuperview() }
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.verticalScrollIndicatorInsets.top = 60
        // The scene names a colour only until its first frame, as the
        // homepage's does. The leaves are a second canvas in front.
        view.loadHTMLString("""
            <!doctype html>
            <meta name="viewport" content="width=device-width, viewport-fit=cover">
            <style>
              body { margin: 0; background: white; padding-top: env(safe-area-inset-top) }
              main { position: fixed; inset: 0 }
              canvas { position: absolute; width: 100%; height: 100%; pointer-events: none }
            </style>
            <main><canvas aria-hidden="true" style="background: #30493d"></canvas><canvas aria-hidden="true"></canvas></main>
            """, baseURL: a)
        for _ in 0..<300 where view.isLoading || !tab.pictureUnderClock {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(tab.pictureUnderClock)

        func draw(_ colour: String, on canvas: Int) -> String {
            """
            (() => {
              const canvas = document.querySelectorAll('canvas')[\(canvas)], pen = canvas.getContext('2d');
              canvas.style.background = 'none';
              pen.clearRect(0, 0, canvas.width, canvas.height);
              pen.fillStyle = '\(colour)';
              pen.fillRect(0, 0, canvas.width, canvas.height);
            })();
            """
        }
        let scene = "document.querySelector('canvas').style"
        let leaves = "document.querySelector('canvas + canvas').style"
        let main = "document.querySelector('main').style"
        // Whether the picture is clear behind the clock after a step, and
        // light. Without it, the page is white.
        func check(_ step: String, open: Bool, light: Bool) async throws {
            _ = await tab.ask(step + "; 0")
            for _ in 0..<200 where tab.pictureUnderClock != open || tab.clockIsLight != light {
                try await Task.sleep(for: .milliseconds(10))
            }
            // The last answer may stand until the next reading, so look
            // again after it.
            try await Task.sleep(for: .milliseconds(400))
            #expect(tab.pictureUnderClock == open, "\(step)")
            #expect(tab.clockIsLight == light, "\(step)")
        }
        // Nothing can be read from the leaves yet, so they may hide the scene.
        try await check(draw("#30493d", on: 0), open: false, light: true)
        try await check(draw("#123", on: 1), open: true, light: false)
        try await check(draw("#dfe", on: 0), open: true, light: false)
        try await check(scene + ".zIndex = 1", open: true, light: true)
        // Turned, its foot is behind the clock.
        try await check(scene + ".transform = 'rotate(180deg)'", open: false, light: true)
        try await check(scene + ".cssText = 'background: none'", open: true, light: false)
        // What the page does to a canvas isn't in what the canvas has drawn.
        for effect in ["opacity = 0.5", "maskImage = 'linear-gradient(black, transparent)'", "filter = 'invert(1)'"] {
            try await check(main + "." + effect, open: false, light: true)
            try await check(main + ".cssText = ''", open: true, light: false)
        }
        // Leaves that let the scene through, but not a colour behind them.
        try await check(draw("#1232", on: 1), open: true, light: true)
        try await check(leaves + ".background = '#123'", open: true, light: false)
        for (style, open) in [("background: linear-gradient(#123, #123)", false), ("background: none", true),
                              ("background: none; height: 50%", false), ("background: none", true),
                              ("background: none; box-sizing: border-box; padding-top: 60px", false)] {
            try await check(leaves + ".cssText = '\(style)'", open: open, light: true)
        }
        try await check(leaves + ".cssText = 'background: none'", open: true, light: true)
        try await check(draw("#dfe8", on: 0), open: false, light: true)
        try await check(draw("#30493d", on: 0), open: true, light: false)
        // A darkened page leaves the picture as it was.
        browser.settings.phone.darkPages = true
        tab.applyPageStyle()
        try await check("0", open: true, light: false)
        browser.settings.phone.darkPages = false
        tab.applyPageStyle()
        // A 3D canvas reads as clear once it has been shown, which is with
        // the frame it is drawn in.
        try await check("""
            requestAnimationFrame(() => {
              const canvas = document.querySelector('main').appendChild(document.createElement('canvas'));
              const gl = canvas.getContext('webgl');
              gl.clearColor(1, 1, 1, 1);
              gl.clear(gl.COLOR_BUFFER_BIT);
            })
            """, open: false, light: true)
    }

    @Test func transparentCanvasKeepsThePageContrast() async throws {
        let browser = browser()
        browser.pagesReachClock = true
        let tab = browser.newTab(private: true)
        tab.restore(url: a, title: "A")
        let view = tab.webView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 760)
        view.loadHTMLString("""
            <!doctype html>
            <meta name="viewport" content="width=device-width, viewport-fit=cover">
            <meta name="theme-color" content="white">
            <style>
              body { margin: 0; background: white; padding-top: env(safe-area-inset-top) }
              main { position: fixed; inset: 0 }
              canvas { width: 100%; height: 100%; pointer-events: none }
            </style>
            <main><canvas aria-hidden="true"></canvas></main>
            """, baseURL: a)
        for _ in 0..<300 where view.isLoading || !tab.drawsUnderClock {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(tab.drawsUnderClock)
        for enabled in [false, true, false] {
            browser.settings.phone.darkPages = enabled
            tab.applyPageStyle()
            let filter = await tab.ask("getComputedStyle(document.documentElement).filter") as? String
            #expect(filter?.contains("invert") == enabled)
            #expect(!tab.pictureUnderClock)
            #expect(tab.clockIsLight == !enabled)
        }
    }

    @Test func pullToRefreshFollowsTheAppliedPageFilter() async throws {
        let browser = browser()
        let tab = browser.newTab(private: true)
        tab.restore(url: a, title: "A")
        let view = tab.webView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 760)

        func show(_ title: String, background: String) async throws {
            view.loadHTMLString("""
                <title>\(title)</title>
                <style>body { background: \(background); height: 300vh }</style>
                """, baseURL: a)
            for _ in 0..<300 where view.isLoading || view.title != title {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(view.title == title)
        }

        func expectShade(_ value: CGFloat) async throws {
            func matches() -> Bool {
                var white: CGFloat = 0, alpha: CGFloat = 0
                guard let colour = view.underPageBackgroundColor,
                      colour.getWhite(&white, alpha: &alpha) else { return false }
                return abs(white - value) < 0.01 && alpha == 1
            }
            for _ in 0..<200 where !matches() {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(matches(), "Expected \(value), got \(String(describing: view.underPageBackgroundColor))")
        }

        try await show("Light", background: "white")
        try await expectShade(1)
        for enabled in [true, false, true] {
            browser.settings.phone.darkPages = enabled
            tab.applyPageStyle()
            let filter = await tab.ask("getComputedStyle(document.documentElement).filter") as? String
            #expect(filter?.contains("invert") == enabled)
            try await expectShade(enabled ? 0 : 1)
            #expect(tab.clockIsLight == !enabled)
            #expect(tab.isLight == !enabled)
        }
        _ = await tab.ask("document.adoptedStyleSheets = []")
        view.scrollView.contentOffset.y = 20
        try await expectShade(1)
        tab.applyPageStyle()
        try await expectShade(0)
        try await show("Own dark background", background: "#333")
        try await expectShade(0.2)
        let filter = await tab.ask("getComputedStyle(document.documentElement).filter") as? String
        #expect(filter == "none")
        try await show("Light again", background: "white")
        try await expectShade(0)
    }

    @Test func darkWebsitesLeavesFullPageBackgroundsAndTheReaderAlone() async throws {
        let browser = browser()
        browser.pagesReachClock = true
        browser.settings.phone.darkPages = true
        let tab = browser.newTab(private: true)
        tab.restore(url: a, title: "A")
        let view = tab.webView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 760)
        let paragraph = String(repeating: "We walked along the shore and found a boat. ", count: 12)
        view.loadHTMLString("""
            <meta name="viewport" content="width=device-width, viewport-fit=cover">
            <title>The lake</title>
            <style>body { margin: 0; padding-top: env(safe-area-inset-top) }
            main { min-height: 100vh; background: #111; color: white }</style>
            <main><article><h1>The lake</h1><p>\(paragraph)</p><p>\(paragraph)</p></article></main>
            """, baseURL: a)
        for _ in 0..<300 where view.isLoading || view.title != "The lake" {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(view.title == "The lake")
        let filter = "getComputedStyle(document.documentElement).filter"
        let original = await tab.ask(filter) as? String
        #expect(original == "none")
        #expect(tab.drawsUnderClock)
        // Not on an iPad, where its header would be under the clock.
        browser.pagesReachClock = false
        #expect(!tab.drawsUnderClock)
        #expect(tab.behindClock != nil)
        browser.pagesReachClock = true

        _ = await tab.ask("document.querySelector('main').style.cssText = 'background:white;color:black'")
        tab.applyPageStyle()
        let light = await tab.ask(filter) as? String
        #expect(light?.contains("invert") == true)
        let result = await tab.toggleReading(twins: false)
        try #require(result == .read)
        let article = await tab.ask(filter) as? String
        #expect(article == "none")
        #expect(!tab.drawsUnderClock)
        tab.applyPageStyle()
        let reapplied = await tab.ask(filter) as? String
        #expect(reapplied == "none")
    }

    @Test func explicitTabShortcutsOverrideTheDeckButSearchStaysInItsRoom() {
        let browser = browser()
        browser.openLocation(.newTab, privateRoom: true)
        #expect(browser.active?.isPrivate == false)
        browser.openLocation(.search, privateRoom: true)
        #expect(browser.active?.isPrivate == true)
        browser.openLocation(.newPrivateTab, privateRoom: false)
        #expect(browser.active?.isPrivate == true && browser.privateTabs.isEmpty)
        browser.openLocation(.search, privateRoom: false)
        #expect(browser.active?.isPrivate == false)
    }

    @Test func recentGroupSurvivesTwelveDuplicateClosuresAndRelaunch() {
        let file = folder.appendingPathComponent("recent-group.json")
        let first = browser(session: file)
        let tab = first.newTab(url: a)
        let group = DeviceTabs.Group(id: UUID(), name: "Garden")
        first.assign(group, to: [tab])
        first.close(tab)
        for _ in 0..<12 { first.close(first.newTab(url: b)) }
        first.flush()
        let second = browser(session: file)
        #expect(second.reopenRecent(a).group == group)
    }

    @Test func groupFollowsOpenerAndRecentlyClosedButNotInsertionPosition() {
        let browser = browser()
        let first = browser.newTab(url: a)
        let group = DeviceTabs.Group(id: UUID(), name: "Reading")
        browser.assign(group, to: [first])
        let child = browser.newTab(url: b, after: first)
        #expect(child.group == group)
        browser.close(child)
        let sent = browser.backgroundTab(url: a, title: "Sent", in: browser.spaceID)
        #expect(sent.group == nil)
        #expect(browser.reopenRecent(b).group == group)
    }

    @Test func leavingPrivateDoesNotWakeAClosedGroupMember() throws {
        let browser = browser()
        let member = try #require(browser.active)
        member.restore(url: a, title: "Reading")
        let group = DeviceTabs.Group(id: UUID(), name: "Reading", colour: nil)
        browser.assign(group, to: [member])
        let secret = browser.newTab(url: b, private: true)
        browser.closeWithUndo(member)
        browser.close(secret)
        #expect(browser.active != nil)
        #expect(browser.active?.group == nil)
        #expect(browser.members(of: group.id).first?.putAway == true)
    }

    @Test func aGroupedPageRestsUntilOpenedOrClosedAgain() throws {
        let file = folder.appendingPathComponent("rest.json")
        let group = DeviceTabs.Group(id: UUID(), name: "Reading", colour: "sage")
        let first = browser(session: file)
        let tab = first.newTab(url: a)
        tab.nickname = "Notes"
        first.assign(group, to: [tab])
        first.closeWithUndo(tab)
        let rest = try #require(first.members(of: group.id).first)
        #expect(rest.putAway && !rest.isBuilt)
        #expect(first.active !== rest)
        #expect(first.recentlyClosed.isEmpty)
        first.flush()
        let second = browser(session: file)
        let restored = try #require(second.members(of: group.id).first)
        #expect(restored.putAway && restored.url == a && restored.nickname == "Notes")
        second.select(restored)
        #expect(!restored.putAway)
        second.closeWithUndo(restored)
        let closed = try #require(second.members(of: group.id).first)
        second.closeWithUndo(closed)
        #expect(second.members(of: group.id).isEmpty)
        second.reopenLast()
        #expect(second.members(of: group.id).first?.nickname == "Notes")
    }

    @Test func groupsSurviveRelaunchAndUndoButNotPinning() throws {
        let file = folder.appendingPathComponent("groups.json")
        let group = DeviceTabs.Group(id: UUID(), name: "Reading", colour: "sage")
        let first = browser(session: file)
        let one = first.newTab(url: a)
        let two = first.newTab(url: b)
        first.assign(group, to: [one, two])
        first.flush()
        let second = browser(session: file)
        let members = second.members(of: group.id)
        try #require(members.count == 2)
        #expect(members.allSatisfy { $0.group == group })
        second.closeWithUndo(members)
        second.reopenLast()
        #expect(second.members(of: group.id).count == 2)
        let tab = try #require(second.members(of: group.id).first)
        second.pin(tab)
        #expect(tab.group == nil)
        #expect(second.members(of: group.id).count == 1)
    }

    @Test func numberedAndNextTabShortcutsFollowTheSidebar() {
        let browser = browser()
        let loose = browser.newTab(url: a)
        let row = browser.newTab(url: b)
        browser.pin(row)
        let square = browser.newTab(url: a)
        browser.pin(square, listed: false)
        browser.selectNumber(1)
        #expect(browser.active === square)
        browser.nextTab()
        #expect(browser.active === row)
        browser.selectNumber(9)
        #expect(browser.active === loose)
        browser.nextTab()
        #expect(browser.active === square)
    }

    @Test func recentlyClosedConsumesOnlyTheMatchingReopenNotice() {
        let browser = browser()
        browser.close(browser.newTab(url: a))
        browser.closeWithUndo(browser.newTab(url: b))
        browser.select(browser.reopenRecent(a))
        #expect(browser.toasts.current?.action?.identifier == "reopen-tab")
        browser.select(browser.reopenRecent(b))
        #expect(browser.toasts.current == nil)
        browser.reopenLast()
        #expect(browser.tabs.filter { $0.url == b }.count == 1)
    }

    @Test func reopenCommandFollowsTheSpaceAndTheRemainingClosures() {
        let browser = browser()
        browser.settings.usesSpaces = true
        let home = browser.spaceID
        browser.close(browser.newTab(url: a))
        #expect(browser.canReopenClosedTab)
        browser.addSpace(named: "Work", sharesSignIns: true)
        #expect(!browser.canReopenClosedTab)
        browser.close(browser.newTab(url: b, private: true))
        #expect(!browser.canReopenClosedTab)
        browser.enter(home)
        #expect(browser.canReopenClosedTab)
        browser.select(browser.reopenRecent(a))
        #expect(!browser.canReopenClosedTab)
    }

    @Test func keyboardUndoRestoresCopiesOnceEachAfterTheNoticeExpires() {
        let browser = browser()
        let original = browser.newTab(url: a)
        browser.close(browser.newTab(url: b))
        for name in ["First", "Second"] {
            let copy = browser.newTab(url: a)
            copy.nickname = name
            browser.closeWithUndo(copy)
            browser.toasts.dismiss()
        }
        browser.reopenLast()
        #expect(browser.active !== original)
        #expect(browser.active?.nickname == "Second")
        browser.reopenLast()
        #expect(browser.active?.nickname == "First")
        #expect(browser.tabs.filter { $0.url == a }.count == 3)
        browser.reopenLast()
        #expect(browser.active?.url == b)
        let count = browser.tabs.count
        browser.reopenLast()
        #expect(browser.tabs.count == count)
    }

    @Test func immediateUndoConsumesItsEntryAcrossRelaunch() throws {
        let file = folder.appendingPathComponent("reopen.json")
        let first = browser(session: file)
        first.newTab(url: a)
        first.close(first.newTab(url: a))
        first.closeWithUndo(first.newTab(url: b))
        first.reopenLast()
        first.flush()
        let second = browser(session: file)
        second.reopenLast()
        #expect(second.active?.url == a)
        #expect(second.tabs.filter { $0.url == a }.count == 2)
        #expect(second.tabs.filter { $0.url == b }.count == 1)
    }

    @Test func keyboardNavigationStaysInTheRoomAndReopensTheLastTab() {
        let browser = browser()
        let first = browser.newTab(url: c)
        let last = browser.newTab(url: a)
        browser.nextTab()
        #expect(browser.active === first)
        browser.selectNumber(9)
        #expect(browser.active === last)
        let secret = browser.newTab(url: b, private: true)
        browser.selectNumber(1)
        #expect(browser.active === secret)
        browser.closeWithUndo(secret)
        browser.reopenLast()
        #expect(browser.active?.url == b)
        #expect(browser.active?.isPrivate == true)
        #expect(browser.recentlyClosed.isEmpty)
    }

    @Test func aFirstLaunchShowsNewTabWithoutACard() {
        let browser = browser()
        #expect(browser.tabs.isEmpty)
        #expect(browser.active?.url == nil)
        #expect(browser.active?.isPrivate == false)
    }

    @Test func newTabIsOnlyAdmittedOnceThereIsADestination() throws {
        let b = browser()
        let real = b.newTab(url: a)
        let saved = b.session
        let blank = b.newTab()
        #expect(b.newTab() === blank)
        #expect(b.tabs.map(\.id) == [real.id])
        #expect(b.session == saved)
        #expect(b.frontForSync == real.id)
        #expect(!b.go("  ", in: blank))
        let secret = b.newTab(private: true)
        #expect(b.newTab(private: true) === secret)
        #expect(b.privateTabs.isEmpty)
        b.close(secret)
        #expect(b.active === real)
        #expect(b.recentlyClosed.isEmpty)
        let next = b.newTab()
        #expect(b.go("flowers", in: next))
        #expect(b.active === next && b.tabs.count == 2)
        #expect(b.session.tabs.count == 2)
    }

    @Test func localDestinationsHaveCardsButStayOutOfTheSavedSession() {
        let b = browser()
        for address in ["data:text/html,hello", "about:blank"] {
            let page = b.newTab()
            #expect(b.go(address, in: page))
            #expect(page.url?.absoluteString == address)
            #expect(b.tabs.last === page)
            #expect(b.newTab() !== page)
        }
        #expect(b.tabs.count == 2)
        #expect(b.session.tabs.isEmpty)
        let secret = b.newTab(private: true)
        #expect(b.go("data:text/html,private", in: secret))
        #expect(b.privateTabs.first === secret)
        b.closeAll(private: true)
        #expect(secret.browser == nil)
        #expect(b.privateTabs.isEmpty)
        #expect(b.recentlyClosed.isEmpty)
    }

    @Test func leavingAPrivateDraftClearsItsDownloadNotice() {
        let b = browser()
        let page = b.newTab(url: a)
        for leave in [{ b.select(page) }, { _ = b.newTab() }, { b.closeAll(private: true) }] {
            let draft = b.newTab(private: true)
            b.announce("Downloaded notes.zip", look: .done, key: Downloads.noticeKey(draft.id))
            leave()
            #expect(draft.browser == nil)
            #expect(b.toasts.current == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func closingAPrivateDataDownloadDeletesTheFile() async throws {
        let b = browser()
        let page = b.newTab(private: true)
        try #require(b.go("data:application/octet-stream;base64,SGVsbG8=", in: page))
        _ = page.webView

        // WebKit can take several seconds to hand over even a small file.
        // Follow this tab's download through both registration and completion.
        let states = Observations {
            b.downloads.privateItems.first { $0.privateTab == page.id }?.state
        }
        let result = await states.compactMap { $0 }.first { @Sendable state in state != .going }
        guard case .done(let file) = result else {
            Issue.record("The private download did not finish.")
            return
        }
        #expect(try Data(contentsOf: file) == Data("Hello".utf8))
        b.settings.phone.lockPrivate = true
        let profiles = Profiles(personal: b, file: folder.appendingPathComponent("profiles.json"))
        let work = try #require(profiles.add("Work"))
        #expect(b.privateLocked)
        #expect(profiles.current.downloads.privateItems.isEmpty)
        profiles.open(Space.personalProfileID)
        #expect(b.downloads.privateItems.isEmpty)
        b.privateLocked = false
        #expect(b.downloads.privateItems.first?.file == file)
        profiles.delete(work.id)
        b.closeAll(private: true)
        #expect(page.browser == nil)
        #expect(b.downloads.privateItems.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aNewTabGoesAfterItsOpenerAndInFront() {
        let browser = browser()
        let first = browser.newTab(url: c)
        let last = browser.newTab(url: a)
        let beside = browser.newTab(url: b, select: false, after: first)
        #expect(browser.tabs.map(\.id) == [first.id, beside.id, last.id])
        #expect(browser.activeID == last.id, "a tab opened behind leaves the one in front")
    }

    @Test func closingTheTabInFrontPicksTheNextOfItsKind() {
        let browser = browser()
        let first = browser.newTab(url: c)
        let second = browser.newTab(url: a)
        let hidden = browser.newTab(url: b, private: true)
        let third = browser.newTab(url: c)
        browser.select(second)
        browser.close(second)
        #expect(browser.activeID == third.id, "the next ordinary tab, not the private one between")
        browser.close(third)
        #expect(browser.activeID == first.id, "with none after it, the one before")
        browser.select(hidden)
        browser.close(hidden)
        #expect(browser.activeID == first.id)
    }

    @Test func closingTheLastTabLeavesAnEmptyOne() {
        let browser = browser()
        browser.close(browser.newTab(url: a))
        #expect(browser.tabs.isEmpty)
        #expect(browser.active?.url == nil)
    }

    @Test func typedTextGoesToAnAddressOrASearch() throws {
        let browser = browser()
        let tab = try #require(browser.active)
        #expect(browser.go("example.com", in: tab))
        #expect(tab.url?.absoluteString == "https://example.com")
        #expect(browser.go("eden browser", in: tab))
        #expect(tab.url?.host() == "www.google.com")
        #expect(!browser.go("   ", in: tab), "nothing typed goes nowhere")
    }

    @Test func theEngineChosenIsTheOneSearched() throws {
        let settings = Settings(store: freshDefaults())
        settings.engine = .duckduckgo
        let browser = browser(settings: settings)
        #expect(browser.destination(for: "eden browser")?.host() == "duckduckgo.com")
    }

    @Test func aPagesWindowOpensBesideItWithItsPrivacy() throws {
        let browser = browser()
        let opener = browser.newTab(url: a, private: true)
        let other = browser.newTab(url: b, private: true)
        let opened = try #require(browser.adopt(configuration: Tab.configuration(private: true),
                                                request: URLRequest(url: c), from: opener))
        #expect(opened.isPrivate)
        #expect(opened.url == c)
        #expect(browser.activeID == opened.id)
        let at = try #require(browser.tabs.firstIndex(of: opener))
        #expect(browser.tabs.firstIndex(of: opened) == at + 1)
        #expect(browser.tabs.last?.id == other.id)
    }

    @Test func cleanupLeavesTheUsersFilesAlone() throws {
        let files = folder.appendingPathComponent("Downloads")
        let scratch = folder.appendingPathComponent("Temporary")
        let incoming = scratch.appendingPathComponent("Incoming")
        let manager = FileManager.default
        try manager.createDirectory(at: files, withIntermediateDirectories: true)
        try manager.createDirectory(at: incoming, withIntermediateDirectories: true)
        let hidden = files.appendingPathComponent(".eden-notes.download")
        try Data().write(to: hidden)
        try Data().write(to: incoming.appendingPathComponent("partial"))
        let notes = files.appendingPathComponent("notes.zip")
        try Data().write(to: notes)
        let downloads = Downloads(folder: files, privateFolder: scratch)
        #expect(manager.fileExists(atPath: hidden.path))
        #expect(!manager.fileExists(atPath: incoming.path))
        #expect(downloads.items.map(\.name) == ["notes.zip"])
        try manager.removeItem(at: notes)
        downloads.refresh()
        #expect(downloads.items.isEmpty)
    }

    @Test func aPrivateFileStaysWithThePageThatOpenedItsWindow() async throws {
        let browser = browser()
        let opener = browser.newTab(url: a, private: true)
        let popup = try #require(browser.adopt(configuration: Tab.configuration(private: true),
                                               request: URLRequest(url: b), from: opener))
        browser.newTab(url: c, private: true, select: false, after: opener)
        #expect(popup.returnFromDownload(to: nil) === opener)
        await Task.yield()
        #expect(browser.activeID == opener.id)
        #expect(!browser.tabs.contains(popup))
    }

    @Test func aBlankPopupHandsItsFileToItsOpener() throws {
        let browser = browser()
        let opener = browser.newTab(url: a, private: true)
        let blank = try #require(URL(string: "about:blank"))
        let popup = try #require(browser.adopt(configuration: Tab.configuration(private: true),
                                               request: URLRequest(url: blank), from: opener))
        #expect(popup.returnFromDownload(to: blank, hasPrevious: true) === popup)
        #expect(popup.returnFromDownload(to: b) === popup)
        #expect(popup.returnFromDownload(to: blank) === opener)
    }

    @Test func aScriptedReportInABlankWindowKeepsItsDownload() async throws {
        let browser = browser()
        let opener = browser.newTab(url: a, private: true)
        let blank = try #require(URL(string: "about:blank"))
        let popup = try #require(browser.adopt(configuration: Tab.configuration(private: true),
                                               request: URLRequest(url: blank), from: opener))
        let view = popup.webView
        view.load(URLRequest(url: blank))
        for _ in 0..<200 where view.isLoading || view.url != blank {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(view.url == blank)
        _ = try await view.evaluateJavaScript("document.open(); document.write('<p>Report</p>'); document.close(); true")
        let report = try await view.evaluateJavaScript("document.body.textContent", contentWorld: Tab.world) as? String
        #expect(report == "Report")
        await popup.checkPopup(in: view)
        #expect(popup.returnFromDownload(to: blank) === popup)
        #expect(popup.url == blank)
    }

    @Test func closingAPrivateTabRemovesOnlyItsDownloadNotice() {
        let browser = browser()
        let first = browser.newTab(url: a, private: true)
        let second = browser.newTab(url: b, private: true)
        browser.announce("Downloaded notes.zip", look: .done, key: Downloads.noticeKey(first.id))
        browser.close(second)
        #expect(browser.toasts.current != nil)
        browser.close(first)
        #expect(browser.toasts.current == nil)
    }

    @Test func aFileDoesNotDownloadAgainWhenItsTabComesBack() throws {
        let file = folder.appendingPathComponent("tabs.json")
        let first = browser(session: file)
        let tab = try #require(first.active)
        first.go(b.absoluteString, in: tab)
        #expect(tab.returnFromDownload(to: a) === tab)
        Disk.drain()
        #expect(browser(session: file).active?.url == a)
        first.go(c.absoluteString, in: tab)
        #expect(tab.returnFromDownload(to: nil) === tab)
        #expect(first.tabs.isEmpty && first.newTab() === tab)
        Disk.drain()
        #expect(browser(session: file).active?.url == nil)
    }

    @Test func theSessionKeepsOrdinaryTabsAndNeverPrivateOnes() {
        let browser = browser()
        browser.active?.load(a)
        browser.newTab(url: b)
        browser.newTab(url: c, private: true)
        let session = browser.session
        #expect(session.tabs.map(\.url) == [a.absoluteString, b.absoluteString])
        #expect(session.active == 1, "the space's tab in front before the private one")
        browser.select(browser.tabs[0])
        #expect(browser.session.active == 0)
    }

    @Test func closedPagesSurviveRelaunchButPrivatePagesDoNot() throws {
        let file = folder.appendingPathComponent("tabs.json")
        let first = browser(session: file)
        for n in 0..<14 {
            let url = try #require(URL(string: "https://example.org/\(n)"))
            first.close(first.newTab(url: url))
        }
        first.closeWithUndo(first.newTab(url: a, private: true))
        #expect(first.toasts.current?.text == "Private tab closed")
        first.flush()
        let second = browser(session: file)
        let closed = try #require(second.closedHere[Space.firstID])
        #expect(closed.map(\.url) == (2..<14).map { "https://example.org/\($0)" })
        #expect(second.recentlyClosed.isEmpty)
        #expect(second.privateTabs.isEmpty)
    }

    @Test func closingSectionsKeepsOtherPagesAndTheLatestSection() throws {
        let browser = browser()
        browser.close(browser.newTab(url: a))
        for n in 0..<12 {
            let url = try #require(URL(string: "https://example.org/#section-\(n)"))
            browser.close(browser.newTab(url: url))
        }
        #expect(browser.closedHere[Space.firstID]?.map(\.url) == [a.absoluteString, "https://example.org/#section-11"])
    }

    @Test func closeOthersRespectsGroupBoundariesEvenAfterTheMenuOpens() throws {
        let browser = browser()
        let kept = browser.newTab(url: a)
        let loose = browser.newTab(url: b)
        let moved = browser.newTab(url: c)
        let member = browser.newTab(url: a)
        let group = DeviceTabs.Group(id: UUID(), name: "Reading", colour: "sage")
        browser.assign(group, to: [member])
        let actions = browser.tabActions(kept, rename: {}, closeTab: {})
        let close = try #require(actions.first { $0.title == "Close Other Tabs" })
        browser.assign(group, to: [moved])
        close.perform()
        #expect(browser.members(of: group.id).map(\.id) == [moved.id, member.id])
        #expect(!browser.tabs.contains { $0 === loose })
        let inside = browser.tabActions(member, rename: {}, closeTab: {})
        try #require(inside.first { $0.title == "Close Others in Group" }).perform()
        #expect(browser.members(of: group.id).map(\.id) == [member.id])
        #expect(browser.tabs.contains { $0 === kept })
    }

    @Test func closeOtherPrivateTabsReopensTheWholeGroup() throws {
        let browser = browser()
        let kept = browser.newTab(url: a, private: true)
        let second = browser.newTab(url: b, private: true)
        second.nickname = "Later"
        browser.newTab(url: c, private: true)
        let actions = browser.tabActions(kept, rename: {}, closeTab: {})
        let close = try #require(actions.first { $0.title == "Close Other Tabs" })
        close.perform()
        #expect(browser.privateTabs.count == 1)
        let undo = try #require(browser.toasts.current?.action)
        undo.perform()
        #expect(browser.privateTabs.map(\.url) == [a, b, c])
        #expect(browser.privateTabs[1].nickname == "Later")
        #expect(browser.recentlyClosed.isEmpty)
    }

    @Test func aClosedPinReopensOnThePageItWasShowing() throws {
        let browser = browser()
        let tab = browser.newTab(url: a)
        browser.pin(tab)
        let pin = try #require(tab.pin)
        tab.load(b)
        browser.closeWithUndo(tab)
        let action = try #require(browser.toasts.current?.action)
        action.perform()
        #expect(browser.active?.restsAtHome == false)
        #expect(browser.active?.pin == pin)
        #expect(browser.active?.url == b)
        #expect(browser.pins.def(pin)?.homeURL == a)
    }

    @Test func retryLoadsTheFailedAddressInWebKit() async throws {
        let browser = browser()
        let tab = browser.newTab(private: true)
        tab.restore(url: a, title: "A")
        let view = tab.webView
        let target = try #require(URL(string: "data:text/html,%3Ctitle%3ERetried%3C/title%3E"))
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut,
                            userInfo: [NSURLErrorFailingURLErrorKey: target])
        tab.webView(view, didFailProvisionalNavigation: nil, withError: error)
        #expect(tab.failure?.address == target)
        tab.retry()
        for _ in 0..<300 where view.title != "Retried" {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(view.title == "Retried")
        #expect(tab.failure == nil)
    }

    @Test func keepingAPreviewCountsOnlyOneFinishedVisit() throws {
        let browser = browser()
        let opener = browser.newTab(url: c)
        browser.peek(a, from: opener)
        let early = try #require(browser.peek?.tab)
        browser.keepPeek()
        #expect(browser.history.everything().isEmpty)
        early.finishedPage(a, title: "A")
        #expect(browser.history.visits(to: ["a.example"])["a.example"] == 1)

        browser.peek(b, from: opener)
        let late = try #require(browser.peek?.tab)
        late.finishedPage(b, title: "B")
        #expect(browser.history.everything().count == 1)
        browser.keepPeek()
        #expect(browser.history.visits(to: ["b.example"])["b.example"] == 1)
    }

    @Test func aPrivatePreviewGoesWithItsOpener() throws {
        let browser = browser()
        let opener = browser.newTab(url: a, private: true)
        browser.peek(b, from: opener)
        let preview = try #require(browser.peek?.tab)
        #expect(preview.isPrivate)
        #expect(preview.store === opener.store)
        #expect(!browser.tabs.contains { $0 === preview })
        browser.close(opener)
        #expect(browser.peek == nil)
        #expect(browser.privateTabs.isEmpty)
        #expect(browser.session.tabs.isEmpty)
    }

    @Test func theSessionComesBackAtTheNextLaunch() {
        let file = folder.appendingPathComponent("tabs.json")
        let first = browser(session: file)
        first.active?.load(a)
        first.newTab(url: b)
        first.newTab(url: c, private: true)
        first.select(first.tabs[0])
        Disk.drain()
        let second = browser(session: file)
        #expect(second.tabs.map(\.url) == [a, b])
        #expect(second.tabs.allSatisfy { !$0.isPrivate })
        #expect(second.activeID == second.tabs[0].id)
    }

    @Test func withAPrivateTabInFrontTheSpacesTabComesBackInFront() {
        let file = folder.appendingPathComponent("tabs.json")
        let first = browser(session: file)
        first.active?.load(a)
        first.newTab(url: b)
        first.select(first.tabs[0])
        first.newTab(url: c, private: true)
        #expect(first.session.active == 0, "a private tab is in no session")
        Disk.drain()
        let second = browser(session: file)
        #expect(second.tabs.map(\.url) == [a, b])
        #expect(second.activeID == second.tabs.first?.id, "the one in front before the private tab")
    }

    /// Nothing in Browser makes a tab's page: only showing it does
    /// (PageView), which waits for a test's fresh start to finish clearing.
    @Test func goingSomewhereMakesNoPageUntilItIsShown() throws {
        let browser = browser()
        let tab = try #require(browser.active)
        #expect(browser.go("example.com", in: tab))
        browser.newTab(url: URL(string: "https://example.org/")!)
        #expect(browser.tabs.allSatisfy { !$0.isBuilt })
        #expect(tab.isPending)
    }

    @Test func aRestoredTabLoadsWhenShownAndAPopUpNever() {
        let browser = browser()
        let restored = Tab(owner: .space(Space.firstID))
        restored.restore(url: a, title: "A")
        #expect(restored.isPending, "a restored tab loads its address once shown")
        let opener = browser.newTab(url: b)
        let popUp = browser.adopt(configuration: Tab.configuration(private: false), request: URLRequest(url: c), from: opener)
        #expect(popUp?.url == c, "a pop-up shows the address it was opened at")
        #expect(popUp?.isPending == false, "WebKit loads a pop-up's request itself; it isn't loaded again")
        let later = Tab(owner: .space(Space.firstID))
        later.load(c)
        #expect(later.isPending, "an address asked for before the page is made waits for it")
    }

    /// A test run's ordinary tabs keep their cookies in the test world's own
    /// store, never in the one whoever browses on this device uses.
    @Test func aTestRunNeverUsesTheDefaultWebsiteStore() {
        #expect(Store.testing, "the scheme runs these tests in a test world")
        let store = Tab.configuration(private: false).websiteDataStore
        #expect(store !== WKWebsiteDataStore.default())
        #expect(store.isPersistent)
        #expect(store.identifier == Store.probeStore(1))
        #expect(!Tab.configuration(private: true).websiteDataStore.isPersistent)
    }

    @Test func aBrokenSessionIsSetAsideNotReadOrLost() throws {
        let file = folder.appendingPathComponent("tabs.json")
        try Data("not json".utf8).write(to: file)
        let browser = browser(session: file)
        #expect(browser.tabs.isEmpty)
        let aside = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(aside.contains { $0.hasPrefix("tabs.unreadable-") })
    }
}

/// Hidden elements on iPhone and iPad (Hiding.swift): a private tab puts
/// back what is kept, and its own changes — shared with the windows it opens
/// — last as long as it, never kept, merged with what is kept by selector.
@MainActor
struct HidingTests {
    private let site = "example.com"
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hiding-\(UUID().uuidString)")

    private func browser() -> (Browser, Curtain) {
        let curtain = Curtain(file: folder.appendingPathComponent("hidden.json"))
        curtain.hide(Veil(selector: "#kept", label: "Kept", note: "", date: Date()), on: site)
        let name = "eden-tests-\(UUID().uuidString)"
        let browser = Browser(history: History(file: "history-\(UUID().uuidString).json", read: { _ in nil }),
                              bookmarks: BookmarkStore(file: folder.appendingPathComponent("bookmarks.json")),
                              settings: Settings(store: UserDefaults(suiteName: name)!), curtain: curtain,
                              library: SpaceLibrary(file: nil, store: UserDefaults(suiteName: name)!),
                       pins: PinStore(file: nil),
                              stores: WebsiteStores(settings: UserDefaults(suiteName: name)!), sessionFile: nil)
        return (browser, curtain)
    }

    private func choice(_ selector: String) -> VeilMessage.Choice {
        VeilMessage.Choice(selector: selector, label: selector, note: "")
    }

    @Test func aPrivateTabsOwnHidingIsItsAloneAndNeverKept() throws {
        let (browser, curtain) = browser()
        let shy = browser.newTab(private: true)
        let plain = browser.newTab()
        browser.hide(choice("#mine"), on: site, in: shy)
        browser.hide(choice("#elsewhere"), on: "other.example", in: shy)
        #expect(browser.veils(on: site, in: shy.privateHiding).map(\.selector) == ["#kept", "#mine"], "only this site's")
        #expect(browser.veils(on: site, in: plain.privateHiding).map(\.selector) == ["#kept"], "never another tab's")

        browser.restore(try #require(curtain.veils(on: site).first), on: site, in: shy)
        #expect(browser.veils(on: site, in: shy.privateHiding).map(\.selector) == ["#mine"])
        browser.restoreAll(on: site, in: shy)
        #expect(browser.veils(on: site, in: shy.privateHiding).isEmpty)
        #expect(curtain.veils(on: site).map(\.selector) == ["#kept"], "what is kept, untouched")
        #expect(browser.stylesheets(in: shy.privateHiding)["other.example"] == Curtain.rule("#elsewhere"))
        #expect(browser.stylesheets(in: shy.privateHiding)[site] == "")
    }

    @Test func aPrivateChangeHoldsWhateverIsKeptDoes() throws {
        let (browser, curtain) = browser()
        let shy = browser.newTab(private: true)
        let plain = browser.newTab()

        // Shown here, then no longer kept, then hidden here again: hidden.
        browser.restore(try #require(curtain.veils(on: site).first), on: site, in: shy)
        browser.restoreAll(on: site, in: plain)
        browser.hide(choice("#kept"), on: site, in: shy)
        #expect(browser.veils(on: site, in: shy.privateHiding).map(\.selector) == ["#kept"])

        // Hidden here, then kept too: once.
        browser.hide(choice("#both"), on: site, in: shy)
        browser.hide(choice("#both"), on: site, in: plain)
        let selectors = browser.veils(on: site, in: shy.privateHiding).map(\.selector)
        #expect(selectors == ["#both", "#kept"], "kept first, each once")
    }

    @Test func aPrivateWindowSharesItsOpenersChanges() throws {
        let (browser, _) = browser()
        let page = try #require(URL(string: "https://example.com/"))
        let opener = browser.newTab(url: page, private: true)
        let popUp = try #require(browser.adopt(configuration: Tab.configuration(private: true),
                                               request: URLRequest(url: page), from: opener))
        #expect(popUp.privateHiding === opener.privateHiding, "the same scripts serve both")
        #expect(browser.newTab().privateHiding == nil)
        #expect(browser.newTab(private: true).privateHiding !== opener.privateHiding)
    }
}

/// Your bookmarks, kept in their file as the backup they are, and synced.
@MainActor
struct BookmarkStoreTests {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("bookmarks-\(UUID().uuidString).json")

    @Test func theyComeBackFromTheirFile() throws {
        let store = BookmarkStore(file: file)
        let article = Bookmark.site("Article", try #require(URL(string: "https://example.com/article")))
        store.adopt([Bookmark.folder("Reading", [article])])
        Disk.drain()
        let again = BookmarkStore(file: file)
        #expect(again.roots == store.roots)
    }
}

/// The rows under the address field.
@MainActor
struct SuggestionsTests {
    private func browser() -> Browser {
        let name = "eden-tests-\(UUID().uuidString)"
        return Browser(history: History(file: "history-\(UUID().uuidString).json", read: { _ in nil }),
                       bookmarks: BookmarkStore(file: FileManager.default.temporaryDirectory
                        .appendingPathComponent("bookmarks-\(UUID().uuidString).json")),
                       settings: Settings(store: UserDefaults(suiteName: name)!),
                       library: SpaceLibrary(file: nil, store: UserDefaults(suiteName: name)!),
                       pins: PinStore(file: nil),
                       stores: WebsiteStores(settings: UserDefaults(suiteName: name)!), sessionFile: nil)
    }

    @Test func anAddressGoesFirst() {
        let rows = Suggestions.offers(for: "example.com", in: browser())
        #expect(rows.first?.kind == .known)
        #expect(rows.first?.url.absoluteString == "https://example.com")
    }

    @Test func wordsAreSearchedFirst() {
        let rows = Suggestions.offers(for: "eden browser", in: browser())
        #expect(rows.first?.kind == .search)
        #expect(rows.first?.url.host() == "www.google.com")
    }

    @Test func anOpenTabAPinAndAPendingPageAreOffered() throws {
        let browser = browser()
        let page = URL(string: "https://news.example/today")!
        browser.newTab(url: page, select: false)
        let kept = browser.newTab(url: URL(string: "https://docs.example/guide")!, select: false)
        browser.pin(kept)
        browser.editPin(kept) { $0.name = "Morning Daily Papers" }
        browser.bookmarks.adopt([Bookmark.site("News Bookmark", try #require(URL(string: "https://bookmark.example/news")))])
        let rows = Suggestions.offers(for: "news", in: browser)
        #expect(rows.contains { $0.kind == .open && $0.url == page && $0.tab != nil })
        #expect(rows.contains { $0.kind == .bookmark })
        browser.removePendingPage(try #require(URL(string: "https://bookmark.example/news")))
        #expect(!Suggestions.offers(for: "news", in: browser).contains { $0.kind == .bookmark })
        #expect(Suggestions.offers(for: "morning papers", in: browser).contains { $0.kind == .open && $0.tab == kept.id },
                "a pin by the name it was given")
        kept.load(try #require(URL(string: "https://other.example/")))
        #expect(Suggestions.offers(for: "guide", in: browser).contains { $0.tab == kept.id })
    }

    /// A few open tabs and pins at most, so a space of many pins leaves
    /// room for where you have been.
    @Test func aFewOpenTabsAreOfferedAtMost() {
        let browser = browser()
        for n in 0..<6 { browser.newTab(url: URL(string: "https://news\(n).example/"), select: false) }
        let open = Suggestions.offers(for: "news", in: browser).filter { $0.kind == .open }
        #expect(open.count == Suggestions.mostOpen)
    }

    @Test func theTabInFrontIsNotOfferedAsATabToSwitchTo() {
        let browser = browser()
        browser.newTab(url: URL(string: "https://news.example/today")!)
        #expect(!Suggestions.offers(for: "news", in: browser).contains { $0.kind == .open })
    }

    @Test func aPrivateTabIsNeverOffered() {
        let browser = browser()
        browser.newTab(url: URL(string: "https://secret.example/")!, private: true, select: false)
        #expect(!Suggestions.offers(for: "secret", in: browser).contains { $0.kind == .open })
    }

    @Test func eachPageOnce() {
        let browser = browser()
        let page = URL(string: "https://example.com/")!
        browser.newTab(url: page, select: false)
        browser.newTab(url: page, select: false)
        let rows = Suggestions.offers(for: "example", in: browser)
        let ids = rows.filter { $0.kind != .search }.map { History.identity(for: $0.url) }
        #expect(Set(ids).count == ids.count)
        #expect(Suggestions.offers(for: "   ", in: browser).isEmpty)
    }
}

/// What can be chosen, and what each starts as.
@MainActor
struct SettingsTests {
    @Test func theDefaultsAreGoogleBlockingAndNoHandoff() {
        let name = "eden-tests-\(UUID().uuidString)"
        let settings = Settings(store: UserDefaults(suiteName: name)!)
        #expect(settings.engine == .google)
        #expect(settings.suggestions && settings.syncs)
        #expect(settings.blocks)
        #expect(!settings.handsOff)
    }

    @Test func choicesAreKeptUnderTheMacsKeys() {
        let name = "eden-tests-\(UUID().uuidString)"
        let store = UserDefaults(suiteName: name)!
        let settings = Settings(store: store)
        settings.engine = .kagi
        settings.blocks = false
        settings.handsOff = true
        #expect(store.string(forKey: "search.engine") == "kagi")
        #expect(store.object(forKey: "shield") as? Bool == false)
        #expect(store.bool(forKey: "handoff"))
        let again = Settings(store: store)
        #expect(again.engine == .kagi && !again.blocks && again.handsOff)
    }
}
