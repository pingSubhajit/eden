import EdenCore
import Foundation
import Observation
import UIKit
import WebKit

/// One page: its web view, made the first time it is shown, and what the
/// browser's chrome reads from it. A private tab has a store of its own
/// that keeps nothing once the tab is gone, and leaves no history.
@Observable
final class Tab: NSObject, Identifiable {
    let id = UUID()
    /// Whose it is, for as long as it lives (Spaces.swift).
    let owner: TabOwner
    var privateSites: [String: SiteOptions] = [:]
    var isPrivate: Bool { owner == .private }
    /// The pin it is, if it is one (Pins.swift).
    var pin: UUID?
    /// A pin's tab made to stand at its home, never shown since: nothing of
    /// yours is in it, so a pin taken away elsewhere takes it too.
    @ObservationIgnored var restsAtHome = false
    /// A pin's page closed and not gone back to since, though it may be on
    /// screen again, at its home, beside another.
    @ObservationIgnored var wasClosed = false
    /// How far down the page is read, nought to one, as your other devices
    /// are told (Syncing).
    @ObservationIgnored private(set) var readFraction: Double = 0
    /// The same in twentieths, watched: what a page handed off says, which
    /// changes only a few times down a page (EdenApp's HandoffOffer).
    private(set) var readStep: Double = 0
    /// A page carried on from another device: how it is to be shown once it
    /// has come in (Elsewhere).
    @ObservationIgnored var arrival: Arrival?

    /// How a page from another device was left there.
    struct Arrival: Equatable {
        /// The page it is for: another that comes in instead takes none of it.
        var page: URL
        var scroll: Double?
        var reading: Bool
        /// The device's name, to say where it came from.
        var from: String
    }

    /// Where the tab is, or is going: the page's address once it has one, and
    /// the address a restored tab will load when it is first shown.
    private(set) var url: URL?
    /// The address bar can point ahead of the page WebKit would reload.
    private(set) var committedHost: String?
    var canChangeMode: Bool {
        guard let host = url?.host()?.lowercased(), failure == nil else { return false }
        return !isBuilt || (committedHost == host && !isLoading && built?.isLoading == false && pending == nil)
    }
    private(set) var title = ""
    var nickname: String?
    /// A tab belongs to at most one group, within its own space.
    var group: DeviceTabs.Group? {
        didSet { if group == nil { putAway = false } }
    }
    var putAway = false
    @ObservationIgnored var lastUsed = Date()
    /// True for a page you muted, false for one heard now, nil for neither:
    /// what a site plays in silence is its own business (MediaRelay).
    var mediaMuted: Bool?
    var historyPage: HistoryState?
    var returnToHistory: HistoryState?
    var historySource: UUID?
    var displayTitle: String { historyPage == nil ? nickname ?? title : "History" }
    private(set) var progress = 0.0
    private(set) var isLoading = false
    private var webBack = false
    var canGoBack: Bool { webBack || returnToHistory != nil }
    private(set) var canGoForward = false
    /// Why the page never arrived, shown in place of the page.
    private(set) var failure: PageFailure?
    /// Where the page in front is on its way to, from WebKit's start until
    /// it commits or fails: what a failure names when its error doesn't.
    @ObservationIgnored private var heading: URL?
    @ObservationIgnored private var committedFailure = false
    @ObservationIgnored private var submitting = false
    /// The page stripped back to its article (EdenCore's ReadingMode), until
    /// the next page or a reload.
    private(set) var isReading = false
    /// Whether the page is light, by the colour it is painted, so the bar
    /// over its foot reads on it; nil until it has said.
    var isLight: Bool? { darkened ? false : Tab.isLight(ground) }
    /// The page filter stops at the edge of the document. Match the
    /// space revealed by a pull, then hand its colour back to WebKit.
    private var darkened = false {
        didSet {
            guard darkened != oldValue else { return }
            built?.underPageBackgroundColor = darkened ? .black : nil
        }
    }
    /// What is at the very top of the page as it shows now (its bar, its
    /// header, its banner), read from the page itself and again as it
    /// scrolls: what goes behind the clock.
    private var edge: UIColor?
    /// Whether the page asks for the whole screen and its own styles leave
    /// room for the clock. Many pages ask without leaving any, and their
    /// headers would be under it: those start below it, as any other page.
    private var viewportCoversScreen = false
    /// A page that covers the screen lays out its own controls with
    /// WebKit's safe area. Reading mode has its own layout.
    var drawsUnderClock: Bool {
        viewportCoversScreen && !isReading && failure == nil && (browser?.pagesReachClock ?? true)
    }
    /// Whether the picture filling the screen is light under the clock; nil
    /// when there is none, or something is over it.
    private var pictureIsLight: Bool?
    var pictureUnderClock: Bool { drawsUnderClock && pictureIsLight != nil }
    /// The colour the page names for itself (its theme-color), for when
    /// nothing at its top says.
    private var themeColor: UIColor?
    /// The colour the page is painted, for when it names none either.
    private var ground: UIColor?
    /// When the colour at the top was last asked for, and whether another
    /// ask waits for the next turn: a page scrolled on to rest is read where
    /// it came to rest.
    @ObservationIgnored private var edgeReadAt: CFTimeInterval = 0
    @ObservationIgnored private var edgeReadWaiting = false
    /// The page as it last showed, small: its card in the tab overview.
    /// Kept on disk too for the next launch, never a private tab's
    /// (CardPictures).
    private(set) var snapshot: UIImage?
    @ObservationIgnored private var snapshotURL: URL?
    @ObservationIgnored private var snapshotTicket: PagePictures.Ticket?
    /// Where its pictures are kept: with its browser's.
    @MainActor private var pictures: CardPictures { browser?.pictures ?? .shared }

    @MainActor func closingPicture(for address: URL) -> UIImage? {
        guard !isPrivate, !peeking, failure == nil, url == address else { return nil }
        if snapshotURL == address, snapshotTicket == pictures.ticket(), let snapshot { return snapshot }
        guard !isLoading, built?.url == address, let image = now() else { return nil }
        pictures.keep(image, for: address, store: storeID, ticket: pictures.ticket())
        return image
    }
    @ObservationIgnored private var pictureRevision = 0

    /// Who the tab tells about pages it loads and windows it opens.
    @ObservationIgnored weak var browser: Browser?

    @ObservationIgnored private var configuration: WKWebViewConfiguration
    @ObservationIgnored private var built: WKWebView?
    /// What the page loads when it is first made: a restored tab's address,
    /// or one asked for before the page was. Never a pop-up's, whose page
    /// WebKit loads itself (Browser.adopt).
    @ObservationIgnored private var pending: URL?
    @ObservationIgnored private var watching: [NSKeyValueObservation] = []
    /// Counts the pages the tab has shown, so an answer about one that has
    /// gone is never applied to the next.
    @ObservationIgnored private var generation = 0
    /// Looking for the article now: asking again meanwhile is the same request.
    @ObservationIgnored private var seekingArticle = false

    /// Eden's own content world, where its scripts run apart from the page's.
    static let world = WKContentWorld.world(name: "Eden")
    /// A private tab's own changes to what is hidden (Hiding.swift); nil for
    /// an ordinary tab.
    let privateHiding: PrivateHiding?
    /// The page showing, once WebKit has committed to one with a site.
    private(set) var shown: ShownPage?
    /// Counts the pages committed to, for `shown`.
    @ObservationIgnored private var commits = 0
    /// Opened by a page, for a window it asked for: one that turns out to be
    /// a file alone has nothing to show, and goes (`handOver`).
    @ObservationIgnored private weak var opener: Tab?
    @ObservationIgnored private var keepsBlankPage = false
    /// Shown as a link's preview, not yet a tab (LinkPreview): its own links
    /// go nowhere, a tap opens it, and it leaves no history until kept.
    @ObservationIgnored var peeking = false
    private(set) var previewIsFile = false
    @ObservationIgnored private var finishedPreview: URL?

    /// A visit needs both a finished page and a tab. Either can come first.
    func finishedPage(_ url: URL, title: String) {
        guard !isPrivate, ["http", "https"].contains(url.scheme?.lowercased()) else { return }
        if peeking {
            finishedPreview = url
            return
        }
        let origin = browser?.sync.map { History.Origin(id: $0.device, kind: .here) }
        browser?.history.record(url, title: title, origin: origin)
        MainActor.assumeIsolated { learnIcon(at: url) }
    }

    /// What its page declares as its site's icon, for its browser's to keep.
    /// Not from a link's preview, which leaves no trace until it is kept.
    @MainActor func learnIcon(at url: URL) {
        guard isBuilt, !peeking else { return }
        (browser?.icons ?? .shared).learn(from: self, at: url)
    }

    func keepPreview() {
        peeking = false
        if let finishedPreview, failure == nil, !previewIsFile {
            finishedPage(finishedPreview, title: title)
        }
        finishedPreview = nil
    }

    /// A new tab. `configuration`: made with its space's store (Browser),
    /// or WebKit's own when a page opens a window (Browser.adopt), so the
    /// window keeps its opener; Personal's or a private one's when not given.
    /// `own`: the opener's own changes to what is hidden, which a private
    /// window shares.
    init(owner: TabOwner, configuration: WKWebViewConfiguration? = nil, sharing own: PrivateHiding? = nil) {
        self.owner = owner
        self.configuration = configuration ?? Tab.configuration(private: owner == .private)
        privateHiding = owner == .private ? own ?? PrivateHiding() : nil
        super.init()
    }

    /// The website store its pages are drawn with, by its identifier: nil
    /// for WebKit's default. Its card's picture is kept apart by it
    /// (PagePictures), a space signed in as someone else being another.
    var storeID: UUID? { configuration.websiteDataStore.identifier }
    /// The store itself: a link's preview is drawn with its page's, so it is
    /// signed in as the page is.
    var store: WKWebsiteDataStore { configuration.websiteDataStore }

    /// Where ordinary tabs keep cookies, sign-ins and caches: WebKit's own
    /// store, or for a test run (EDEN_PROBE) one of its own, under the test
    /// world's fixed identifier as on the Mac (Store.probeStore), so a test
    /// never signs in as, or signs out, whoever browses on the same device.
    static let ordinaryStore: WKWebsiteDataStore = Store.testing
        ? WKWebsiteDataStore(forIdentifier: Store.probeStore(1))
        : .default()

    /// What every page is made with: Eden's own name in the user agent as
    /// Safari's version, and for a private tab a store that keeps nothing.
    static func configuration(private isPrivate: Bool) -> WKWebViewConfiguration {
        configuration(store: isPrivate ? .nonPersistent() : ordinaryStore)
    }

    /// The same, with `store`: a space's own, say (WebsiteStores).
    static func configuration(store: WKWebsiteDataStore) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(GuidePages(), forURLScheme: FieldGuide.scheme)
        configuration.websiteDataStore = store
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        configuration.applicationNameForUserAgent = "Version/\(safariVersion) Mobile/15E148 Safari/604.1"
        return configuration
    }

    /// The system's Safari version, which pages expect in the user agent.
    private static var safariVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion)"
    }

    /// The page, built the first time something asks for it: a session of
    /// tabs coming back costs nothing until each is looked at.
    var webView: WKWebView {
        if let built { return built }
        restsAtHome = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        view.allowsLinkPreview = true
        // Find on Page, from the page menu or ⌘F.
        view.isFindInteractionEnabled = true
        view.isInspectable = true
        view.navigationDelegate = self
        view.uiDelegate = self
        view.accessibilityIdentifier = "page"
        view.addGestureRecognizer(PageUse { [weak self] in
            guard let self else { return }
            if !isPrivate { SessionCookies.shared.active(configuration.websiteDataStore) }
            browser?.focusPage(self)
        })
        PageSwipe.install(on: view, tab: self)
        // A link held: its page, in a preview (LinkPreview).
        view.addGestureRecognizer(LinkHold { [weak self] point in self?.held(at: point) })
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulled(_:)), for: .valueChanged)
        view.scrollView.refreshControl = refresh
        let scripts = configuration.userContentController
        scripts.removeScriptMessageHandler(forName: "edenPicture", contentWorld: Self.world)
        scripts.add(PictureRelay(), contentWorld: Self.world, name: "edenPicture")
        scripts.removeScriptMessageHandler(forName: IconRelay.name, contentWorld: Self.world)
        scripts.add(IconRelay(), contentWorld: Self.world, name: IconRelay.name)
        Shield.shared.protect(configuration.userContentController)
        browser?.prepare(configuration.userContentController, for: self)
        built = view
        watch(view)
        if let pending {
            self.pending = nil
            // Not before the blocker's list is ready, at launch
            // (Shield.whenReady), and signed in as it was: its store's
            // sessions back first (SessionCookies).
            let store = configuration.websiteDataStore
            Shield.shared.whenReady { [weak view] in
                SessionCookies.shared.whenRestored(store) { [weak view] in
                    view?.load(URLRequest(url: pending))
                }
            }
        }
        return view
    }

    /// Returning to a page can renew a sign-in without a navigation.
    func resumeSessionChecks() {
        if let built { SessionCookies.shared.active(built.configuration.websiteDataStore) }
    }

    /// A finished request can still be several frames ahead of the screen.
    /// Wait for a single pixel from the next paint before lifting a cover.
    @MainActor
    func waitForPaint() async {
        guard let built, built.window != nil, !built.bounds.isEmpty else { return }
        let config = WKSnapshotConfiguration()
        config.rect = CGRect(x: 0, y: 0, width: 1, height: 1)
        config.afterScreenUpdates = true
        _ = try? await built.takeSnapshot(configuration: config)
    }

    /// Whether the page has been made yet.
    var isBuilt: Bool { built != nil }

    // MARK: - going places

    /// The tab goes to `url`, now if its page is made, else when it is.
    func load(_ url: URL) {
        historyPage = nil
        putAway = false
        failure = nil
        self.url = url
        browser?.admitDestination(self)
        if let built {
            Shield.shared.tune(configuration.userContentController, for: url.host())
            // Not before the blocker's list is ready, at launch
            // (Shield.whenReady): sent somewhere else meanwhile, it goes there.
            let store = configuration.websiteDataStore
            Shield.shared.whenReady { [weak self, weak built] in
                guard self?.url == url else { return }
                SessionCookies.shared.whenRestored(store) { [weak built] in
                    built?.load(URLRequest(url: url))
                }
            }
        } else {
            pending = url
        }
    }

    /// A tab from the last session: its address and title, loaded when it is
    /// first shown.
    func restore(url: URL, title: String) {
        self.url = url
        self.title = title
        pending = url
        browser?.admitDestination(self)
    }

    /// A pop-up's address, to show until its page says where it is: WebKit
    /// loads the request itself, with its method and body, into the page
    /// handed back to it — loading it here too would send it twice, a form's
    /// POST again as a bare GET.
    func opening(_ url: URL?, from opener: Tab) {
        self.url = url
        self.opener = opener
    }

    /// Back and forward say at once where they lead: WebKit says so only
    /// once the page gone to commits, after it has loaded, so the buttons
    /// would lag behind the tap. What WebKit says later stands (`settled`).
    func goBack() {
        if let state = returnToHistory, built?.canGoBack != true {
            browser?.returnToHistory(from: self, state: state)
            return
        }
        guard let built, built.goBack() != nil else { return }
        canGoForward = true
        webBack = built.backForwardList.backList.count > 1
    }

    func goForward() {
        guard let built, built.goForward() != nil else { return }
        webBack = true
        canGoForward = built.backForwardList.forwardList.count > 1
    }

    /// The pages behind, nearest first, and those ahead: what holding the
    /// back or forward button offers, as in Safari.
    var backList: [WKBackForwardListItem] { built.map { Array($0.backForwardList.backList.reversed()) } ?? [] }
    var forwardList: [WKBackForwardListItem] { built?.backForwardList.forwardList ?? [] }

    /// Straight to one of those pages, the buttons saying so at once as above.
    func go(to item: WKBackForwardListItem) {
        guard let built else { return }
        let list = built.backForwardList
        let behind = list.backList.firstIndex(of: item)
        let ahead = list.forwardList.firstIndex(of: item)
        guard built.go(to: item) != nil else { return }
        if let behind {
            canGoForward = true
            webBack = behind > 0
        } else if let ahead {
            webBack = true
            canGoForward = ahead < list.forwardList.count - 1
        }
    }

    /// Back and forward as WebKit has them, once a step has landed or come
    /// to nothing.
    private func settled(_ webView: WKWebView) {
        if webBack != webView.canGoBack { webBack = webView.canGoBack }
        if canGoForward != webView.canGoForward { canGoForward = webView.canGoForward }
    }

    /// Once a response commits, only WebKit has the complete request and
    /// can ask before resending a form. Before commit, a failed submission
    /// goes back to the form so its owner can decide whether to send again.
    func retry() {
        if let address = failure?.address, !committedFailure {
            if submitting, let previous = built?.url {
                failure = nil
                url = previous
                submitting = false
                browser?.tabChanged(self)
            } else if !submitting {
                load(address)
            } else {
                failure = nil
                url = nil
                submitting = false
            }
            return
        }
        failure = nil
        reload()
    }

    var retryLabel: String {
        submitting && !committedFailure ? (built?.url == nil ? "Back" : "Back to Form") : "Try Again"
    }

    func reload() {
        if failure != nil { return retry() }
        // Whatever was being looked for is for the page as it was.
        generation += 1
        isReading = false
        if let built, built.url != nil { built.reload() } else if let url { load(url) }
    }

    /// Whether the page has an address to load once it is made.
    var isPending: Bool { pending != nil }

    // MARK: - hiding (Hiding.swift)

    /// The page's content controller, shared with the windows it opens.
    var contentController: WKUserContentController { configuration.userContentController }

    /// One of Eden's scripts run on the page showing, in Eden's world.
    func run(_ script: String) {
        built?.evaluateJavaScript(script, in: nil, in: Tab.world)
    }

    /// A function body of Eden's run on the page showing, in Eden's world,
    /// with `arguments` as its named parameters: what it returns, or nil
    /// with no page or for an error.
    @MainActor func call(_ body: String, arguments: [String: Any]) async -> Any? {
        guard let built else { return nil }
        return try? await built.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: Tab.world)
    }

    /// Only the visible document. Never wake a sleeping tab for another device.
    func continuePicture(for address: String) async -> CGImage? {
        guard !isPrivate, !peeking, failure == nil, !isLoading, let built, built.window != nil,
              url?.absoluteString == address, built.url == url else { return nil }
        let document = generation
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = 360
        config.afterScreenUpdates = false
        guard let image = try? await built.takeSnapshot(configuration: config),
              generation == document, built === self.built, built.url?.absoluteString == address,
              browser?.active === self, let cg = image.cgImage else { return nil }
        return cg
    }

    /// Use the inset that was actually on this web view at capture time.
    /// A page loaded just for a preview has no browser controls over it.
    private func clock(in page: WKWebView) -> CardPictures.Clock? {
        let top = page.obscuredContentInsets.top
        guard top > 0, top < page.bounds.height, let colour = behindClock else { return nil }
        return CardPictures.Clock(colour: colour, share: top / page.bounds.height)
    }

    /// Keep a small card with the clock's background. Hand back WebKit's
    /// original image, or nil if there is no page to capture.
    @MainActor func capture() async -> UIImage? {
        guard let built, built.window != nil, let url, failure == nil, !peeking else { return nil }
        let document = generation
        pictureRevision += 1
        let revision = pictureRevision
        // Taken before drawing: a picture drawn across Clear History isn't kept.
        let ticket = pictures.ticket()
        let band = clock(in: built)
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = false
        guard let image = try? await built.takeSnapshot(configuration: configuration) else { return nil }
        await keep(image, for: url, document: document, revision: revision, ticket: ticket, clock: band)
        return image
    }

    /// The page as it is on screen, now: drawn from what the screen already
    /// shows, in this very frame, for a motion that starts under the finger
    /// and can't wait the frame or two WebKit's own picture takes
    /// (`capture`). Kept small as its card too, as `capture` keeps it. Nil
    /// with no page on screen.
    @MainActor func now() -> UIImage? {
        // A page that never arrived is drawn over the page by SwiftUI, which
        // the web view's picture wouldn't show.
        guard let built, built.window != nil, let url, failure == nil, built.bounds.width > 0 else { return nil }
        // Taken before drawing: a picture drawn across Clear History isn't kept.
        let ticket = pictures.ticket()
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        let ground = unpainted
        let bounds = built.bounds
        var drawn = false
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            // Opaque, on the page's own ground first: where it hasn't painted
            // a see-through picture came out black.
            ground.setFill()
            context.fill(bounds)
            drawn = built.drawHierarchy(in: bounds, afterScreenUpdates: false)
            clock(in: built)?.draw(in: bounds, scale: format.scale, context: context)
        }
        // Nothing drawn: no picture, rather than the bare ground kept as
        // the card over a good one.
        guard drawn else { return nil }
        // Kept as the card a moment later, so the motion's first frame isn't
        // held up by the card's drawing and writing.
        pictureRevision += 1
        let revision = pictureRevision
        let document = generation
        Task { @MainActor [weak self] in
            await self?.keep(image, for: url, document: document, revision: revision, ticket: ticket)
        }
        return image
    }

    /// What lies behind the page where it hasn't painted: its own colour
    /// once it has said, the system's ground before.
    private var unpainted: UIColor {
        let traits = built?.traitCollection ?? UITraitCollection.current
        if let colour = built?.underPageBackgroundColor?.resolvedColor(with: traits), colour.cgColor.alpha >= 1 {
            return colour
        }
        return UIColor.systemBackground.resolvedColor(with: traits)
    }

    /// `image` kept small as the page's card, and on disk for the next
    /// launch, never a private tab's (CardPictures).
    @MainActor private func keep(_ image: UIImage, for url: URL, document: Int, revision: Int,
                                 ticket: PagePictures.Ticket, clock: CardPictures.Clock? = nil) async {
        guard pictureRevision == revision, generation == document, self.url == url else { return }
        let picture = await Task.detached(priority: .utility) { CardPictures.thumbnail(image, clock: clock) }.value
        guard pictureRevision == revision, generation == document, self.url == url, built != nil,
              !peeking, failure == nil, pictures.ticket() == ticket else { return }
        snapshot = picture
        snapshotURL = url
        snapshotTicket = ticket
        if !isPrivate {
            pictures.fronts.captured(picture, for: url, store: storeID)
            pictures.keep(picture, for: url, store: storeID, ticket: ticket)
        }
    }

    /// A picture of its page found for it (CardPictures), while it has none
    /// of its own.
    @MainActor func adopt(snapshot picture: UIImage) {
        if snapshot == nil { snapshot = picture }
    }

    /// The same, and what it answered: nil for no page, or no answer.
    @MainActor func ask(_ script: String) async -> Any? {
        guard let built else { return nil }
        return try? await built.evaluateJavaScript(script, in: nil, contentWorld: Tab.world)
    }

    var isOnScreen: Bool { built?.window != nil }

    /// Whether the page has the keyboard, or takes its keys.
    var hasKeys: Bool { built?.scrollView.subviews.contains { $0.isFirstResponder } == true }

    /// Whether this tab's page is `page`.
    func shows(_ page: WKWebView?) -> Bool { page != nil && built === page }

    // MARK: - a link held (LinkPreview)

    /// A finger held at `point`, in the page's scroll view: the link under
    /// it, if it leads to a web page, shown in a preview over this one.
    /// Asked of the page by where the finger is in the document, which
    /// holds however the page is scrolled, zoomed or inset under the bars.
    private func held(at point: CGPoint) {
        guard !peeking, let built, let browser, browser.picking == nil else { return }
        let document = generation
        let zoom = max(0.01, built.scrollView.zoomScale)
        let at = ["x": Double(point.x / zoom), "y": Double(point.y / zoom)]
        Task { @MainActor [weak self] in
            guard let self, let found = await self.call(LinkHold.probe, arguments: at) as? String,
                  generation == document, self.browser?.active === self,
                  let link = URL(string: found), Continuity.page(link) != nil else { return }
            self.browser?.peek(link, from: self)
        }
    }

    /// Whatever the hold picked on the page, let go: it picks the word
    /// under the finger as the preview opens, and again as it closes.
    func unselect() {
        run("window.getSelection && window.getSelection().removeAllRanges()")
    }

    // MARK: - reading

    /// Into reading mode, or out of it, which reloads the page. How it went
    /// (`.gone` too when a look was already under way, the same request).
    func toggleReading(twins: Bool) async -> ReadingMode.Outcome {
        guard let built, Continuity.page(url) != nil else { return .nothing }
        guard !isReading else {
            reload()
            return .read
        }
        guard !seekingArticle else { return .gone }
        seekingArticle = true
        defer { seekingArticle = false }
        let asked = generation
        let page = built.url
        let outcome = await ReadingMode.enter(built, twins: twins, look: .system, world: Tab.world) { [weak self, weak built] in
            guard let self, let built else { return false }
            return self.generation == asked && self.built === built && built.url == page
        }
        if outcome == .read {
            isReading = true
            // Reading mode replaces the page in place. Drop the site's
            // filter so the article can follow the system appearance.
            applyPageStyle()
        }
        return outcome
    }

    func stop() { built?.stopLoading() }

    /// The system's find bar over the page, its keyboard with it.
    func find() {
        if let historyPage { historyPage.focus += 1; return }
        built?.findInteraction?.presentFindNavigator(showingReplace: false)
    }

    /// Whether the find bar is up over the page.
    var isFinding: Bool { built?.findInteraction?.isFindNavigatorVisible ?? false }

    @objc private func pulled(_ control: UIRefreshControl) {
        reload()
        control.endRefreshing()
    }

    /// The page and everything it keeps let go, as the tab closes.
    func close() {
        // A draft can be replaced without ever passing through Browser.close.
        if isPrivate { browser?.downloads.forget(privateTab: id) }
        // Nothing it is still asked does anything to the browser.
        browser = nil
        watching.forEach { $0.invalidate() }
        watching = []
        built?.stopLoading()
        built?.navigationDelegate = nil
        built?.uiDelegate = nil
        built?.removeFromSuperview()
        built = nil
    }

    // MARK: - following the page

    private func watch(_ view: WKWebView) {
        watching = [
            view.scrollView.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
                MainActor.assumeIsolated { self?.scrolled(scroll) }
            },
            view.observe(\.title, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.titleChanged(view.title ?? "") }
            },
            view.observe(\.url, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { if let url = view.url { self?.url = url } }
            },
            view.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated {
                    self?.progress = view.estimatedProgress
                    // Far enough in that the page's top has likely drawn:
                    // its colour, long before the page has finished.
                    if view.estimatedProgress >= 0.3 { self?.readEdge(force: false) }
                }
            },
            view.observe(\.isLoading, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.isLoading = view.isLoading }
            },
            view.observe(\.canGoBack, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.webBack = view.canGoBack }
            },
            view.observe(\.canGoForward, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.canGoForward = view.canGoForward }
            },
            view.observe(\.underPageBackgroundColor, options: [.initial, .new]) { [weak self] view, _ in
                MainActor.assumeIsolated {
                    let ground = view.underPageBackgroundColor?.resolvedColor(with: view.traitCollection)
                    if self?.ground != ground { self?.ground = ground }
                    // The page painting itself as it arrives: its top too,
                    // long before it has finished.
                    self?.readEdge(force: false)
                }
            },
            view.observe(\.themeColor, options: [.initial, .new]) { [weak self] view, _ in
                MainActor.assumeIsolated {
                    let theme = view.themeColor?.resolvedColor(with: view.traitCollection)
                    if self?.themeColor != theme { self?.themeColor = theme }
                }
            },
        ]
    }

    // MARK: - behind the clock

    /// What goes behind the clock: what is at the top of the page, else the
    /// colour it names for itself, else the one it is painted. Nothing for
    /// a page that never arrived, drawn on the app's own ground.
    private var clockColour: UIColor? {
        guard failure == nil else { return nil }
        if darkened { return edge ?? .black }
        return edge ?? Tab.opaque(themeColor) ?? Tab.opaque(ground)
    }

    /// Keep the page itself visible in both the live tab and its picture.
    /// Its edge still tells us which colour to use for the clock.
    var behindClock: UIColor? { drawsUnderClock ? nil : clockColour }
    // The page filter leaves canvas colours alone. If the canvas is
    // transparent, keep using the page colour with its filter applied.
    var clockIsLight: Bool? { pictureUnderClock ? pictureIsLight : Tab.isLight(clockColour) }

    /// `colour` as a solid one, or nil for one too clear to stand behind the
    /// clock.
    private static func opaque(_ colour: UIColor?) -> UIColor? {
        guard let colour, colour.cgColor.alpha > 0.5 else { return nil }
        return colour.withAlphaComponent(1)
    }

    /// A picture can fill the screen and recede again with the scroll
    /// position unchanged, and a stylesheet can arrive that leaves room for
    /// the clock. Ask the current document again each time.
    private final class PictureRelay: NSObject, WKScriptMessageHandler {
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let view = message.webView,
                  let tab = view.navigationDelegate as? Tab, tab.shows(view) else { return }
            tab.readEdge(force: true)
        }
    }

    /// Apply the sheet and read its result in one trip to the document.
    /// A settings change can happen without any scroll or navigation.
    func applyPageStyle() {
        guard isBuilt else { return }
        readEdge(force: true, applying: pageStyleScript)
    }

    /// The colour at the top of the page, asked of the page: `force` at
    /// once, otherwise no more often than Tokens.Motion.edgeRead, as it
    /// scrolls.
    private func readEdge(force: Bool, applying style: String? = nil) {
        guard let built, url != nil, failure == nil else {
            if edge != nil { edge = nil }
            return
        }
        let now = CACurrentMediaTime()
        let wait = edgeReadAt + Tokens.Motion.edgeRead - now
        guard force || wait <= 0 else {
            // Read once more when the wait is over, so where the page comes
            // to rest is always read.
            guard !edgeReadWaiting else { return }
            edgeReadWaiting = true
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                self?.edgeReadWaiting = false
                self?.readEdge(force: true)
            }
            return
        }
        edgeReadAt = now
        let page = generation
        // Follow the picture until it passes the clock, even as its corners
        // start to move away from the very edge of the screen.
        let clockY = max(1, built.scrollView.verticalScrollIndicatorInsets.top / 2)
        let script = (style ?? "") + Self.roomScript + Self.edgeScript + "(\(clockY), \(Tokens.Motion.edgeRead * 1000))"
        built.evaluateJavaScript(script, in: nil, in: Self.world) { [weak self, weak built] result in
            guard let self, let built, self.built === built, self.generation == page,
                  let sample = (try? result.get()) as? [String: Any],
                  let darkened = sample["darkened"] as? Bool,
                  let cover = sample["cover"] as? Bool else { return }
            let css = sample["colour"] as? String
            let colour = css.flatMap { Self.colour(css: $0, darkened: darkened) }
            if colour != self.edge { self.edge = colour }
            if darkened != self.darkened { self.darkened = darkened }
            if cover != self.viewportCoversScreen { self.viewportCoversScreen = cover }
            let picture = sample["picture"] as? Bool
            if picture != self.pictureIsLight { self.pictureIsLight = picture }
        }
    }

    /// Whether the page is to cover the screen: it asks to, and its styles
    /// use the clock's inset. Kept in the document, since the page is asked
    /// often as it scrolls: a sheet is read once, and again only when rules
    /// have come or gone in it. A rule the page rewrites in place isn't seen,
    /// which would take reading them all each time: that page stays below the
    /// clock, where its header shows. A yes stays until the next document, so
    /// the page can't jump back and forth.
    private static let roomScript = """
    globalThis.edenRoom ??= (() => {
      const inset = /env\\(\\s*safe-area-inset-top/i;
      const queries = new Map(), skipped = new Set();
      let read = new WeakMap(), found = false;
      function applies(media) {
        const text = media?.mediaText;
        if (!text) return true;
        if (!queries.has(text)) queries.set(text, matchMedia(text));
        return queries.get(text).matches;
      }
      // Notes each list of rules it goes through in `lists`, to tell later
      // whether the sheet has changed.
      function inRules(rules, lists) {
        lists.push({ rules, count: rules.length, last: rules[rules.length - 1] });
        for (const rule of rules) {
          // Room left only in print, or in an app on the Home Screen, isn't
          // left here.
          if (!applies(rule.media)) { skipped.add(rule.media.mediaText); continue; }
          if (rule instanceof CSSSupportsRule && !CSS.supports(rule.conditionText)) continue;
          if (rule.style && inset.test(rule.style.cssText)) return true;
          // A group can be empty until the page fills it.
          const inner = rule.cssRules;
          if (inner && (inner.length || !rule.style) && inRules(inner, lists)) return true;
        }
        return false;
      }
      const unchanged = list => list.rules.length === list.count && list.rules[list.count - 1] === list.last;
      function inSheet(sheet, media) {
        if (!sheet || sheet.disabled || sheet === globalThis.edenPageStyle?.sheet || !applies(media)) return false;
        let rules;
        // Another origin's sheet can't be read, and counts as leaving none.
        try { rules = sheet.cssRules; } catch { return false; }
        // Imports come first in a sheet, and arrive after it.
        for (const rule of rules) {
          if (rule instanceof CSSImportRule) {
            if (inSheet(rule.styleSheet, rule.media)) return true;
          } else if (!(rule instanceof CSSLayerStatementRule)) break;
        }
        if (read.get(sheet)?.every(unchanged)) return false;
        const lists = [];
        read.set(sheet, lists);
        return inRules(rules, lists);
      }
      function leavesRoom() {
        if (found) return true;
        // Rules passed over may apply now that the screen has turned.
        if ([...skipped].some(text => queries.get(text).matches)) {
          read = new WeakMap();
          skipped.clear();
        }
        // Only env() is the clock's own inset: pages give the same name to
        // properties of their own.
        found = [...document.querySelectorAll('[style*="safe-area-inset-top"]')].some(e => inset.test(e.style?.cssText)) ||
          [...document.styleSheets, ...document.adoptedStyleSheets].some(sheet => inSheet(sheet, sheet.media));
        return found;
      }
      function covers() {
        const viewport = document.head?.querySelector('meta[name="viewport" i]')?.content || '';
        return /(?:^|[,;\\s])viewport-fit\\s*=\\s*cover(?=$|[,;\\s])/i.test(viewport) && leavesRoom();
      }
      // Say so as soon as the sheet that leaves room is here, so the page is
      // in its place by the time it is first drawn.
      document.addEventListener('load', event => {
        if (!found && event.target.sheet && covers()) window.webkit.messageHandlers.edenPicture.postMessage(null);
      }, true);
      return { covers };
    })();
    """

    /// The first element under the top of the page with a colour of its
    /// own, from the left where logos don't sit, the middle and the right:
    /// two that agree win, else the left's, else the body's. Any colour as
    /// rgb(), a canvas turning whatever CSS gives (oklch, a name) into one.
    private static let edgeScript = """
    (function(clockY, wait){
      var pen = null;
      function rgb(c){ if (!c || /^rgba?\\(/.test(c)) return c;
        pen = pen || document.createElement('canvas').getContext('2d', { willReadFrequently: true });
        pen.clearRect(0, 0, 1, 1); pen.fillStyle = 'rgba(0,0,0,0)'; pen.fillStyle = c; pen.fillRect(0, 0, 1, 1);
        var d = pen.getImageData(0, 0, 1, 1).data; return 'rgba(' + d[0] + ',' + d[1] + ',' + d[2] + ',' + (d[3] / 255) + ')'; }
      // The channels of a colour, or null for one too clear to stand behind
      // the clock.
      function solid(c){ const p = c?.match(/rgba?\\(([^)]+)\\)/)?.[1].split(',').map(parseFloat);
        return p && (p.length < 4 || p[3] > 0.5) ? p : null; }
      function bg(e){ while (e && e.nodeType === 1) {
        var c = rgb(getComputedStyle(e).backgroundColor);
        if (solid(c)) return c;
        e = e.parentElement; } return null; }
      const style = globalThis.edenPageStyle;
      const darkened = !!style?.darkened && document.adoptedStyleSheets.includes(style.sheet) &&
        getComputedStyle(document.documentElement).filter.includes('invert(');
      const cover = globalThis.edenRoom.covers();
      let picture = null;
      if (cover) {
        const art = document.querySelectorAll('canvas[aria-hidden="true"]');
        if (art.length) {
          const state = globalThis.edenPictures ??= {};
          state.y = clockY / (visualViewport?.scale || 1);
          state.darkened = darkened;
          function fillsScreen(canvas) {
            const y = state.y, r = canvas.getBoundingClientRect();
            return r.left <= y && r.top <= y && r.right >= innerWidth - y && r.bottom >= innerHeight - y &&
              getComputedStyle(canvas).pointerEvents === 'none';
          }
          // How far apart to look along the status bar, and how far in from
          // the sides to start.
          const step = () => Math.max(12, state.y / 2);
          function uncovered() {
            // Decorative canvases pass touches through to their container.
            // Check across each end of the status bar and the centre.
            if (!state.active || !fillsScreen(state.active)) return false;
            const behind = x => document.elementFromPoint(x, state.y) === state.active.parentElement;
            for (let x = step(); x < innerWidth / 3; x += step()) {
              if (!behind(x) || !behind(innerWidth - x)) return false;
            }
            return behind(innerWidth / 2);
          }
          // Whether a canvas shows as it was drawn, from edge to edge:
          // neither it nor anything it is in turns, mirrors, crops, hides,
          // fades or recolours it. Eden's own page filter inverts the page
          // and then the canvas back, so those two have it.
          function plain(canvas) {
            const { objectFit, backgroundImage, padding, borderWidth } = getComputedStyle(canvas);
            if (objectFit !== 'fill' || backgroundImage !== 'none' || padding !== '0px' || borderWidth !== '0px') return false;
            for (let e = canvas; e; e = e.parentElement) {
              const style = getComputedStyle(e), m = new DOMMatrixReadOnly(style.transform);
              const ours = state.darkened && (e === canvas || e === document.documentElement);
              if (!m.is2D || m.b || m.c || m.a <= 0 || m.d <= 0 || style.rotate !== 'none' || style.scale.includes('-') ||
                style.maskImage !== 'none' || style.clipPath !== 'none' || style.mixBlendMode !== 'normal' ||
                style.opacity !== '1' || style.filter !== (ours ? 'invert(1) hue-rotate(180deg)' : 'none')) return false;
            }
            return true;
          }
          // Where a canvas stands among the ones beside it.
          function level(canvas) {
            const { zIndex, position } = getComputedStyle(canvas);
            return zIndex === 'auto' ? (position === 'static' ? -0.5 : 0) : Number(zIndex);
          }
          // What the canvases there show behind the clock, from the back to
          // the front, in a few dots along it: null unless it is solid all
          // the way, and it is sure what each of them shows.
          function drawn() {
            const layers = Array.from(state.active.parentElement.querySelectorAll(':scope > canvas')).filter(c => {
              const r = c.getBoundingClientRect();
              return r.width && r.top <= state.y && r.bottom > state.y && r.left < innerWidth && r.right > 0 &&
                getComputedStyle(c).visibility === 'visible';
            }).sort((a, b) => level(a) - level(b));
            if (!layers.every(c => c.width && c.height && fillsScreen(c) && plain(c))) return null;
            const dots = 16, inset = step();
            const strip = () => Object.assign(document.createElement('canvas'), { width: dots, height: 1 })
              .getContext('2d', { willReadFrequently: true });
            const one = state.one ??= strip(), all = state.all ??= strip();
            const read = pen => Array.from(pen.getImageData(0, 0, dots, 1).data);
            try {
              all.clearRect(0, 0, dots, 1);
              for (const canvas of layers) {
                const r = canvas.getBoundingClientRect(), x = canvas.width / r.width, y = canvas.height / r.height;
                one.clearRect(0, 0, dots, 1);
                one.drawImage(canvas, (inset - r.left) * x, (state.y - r.top) * y,
                  (innerWidth - 2 * inset) * x, 1, 0, 0, dots, 1);
                // A 3D canvas reads as clear or black once it has been shown,
                // so neither says what is there.
                if (!read(one).some((n, i) => n && i % 4 < 3)) return null;
                all.fillStyle = getComputedStyle(canvas).backgroundColor;
                all.fillRect(0, 0, dots, 1);
                all.drawImage(one.canvas, 0, 0);
              }
              const sum = [0, 0, 0, 0];
              read(all).forEach((n, i) => { sum[i % 4] += n / dots; });
              return sum[3] === 255 ? sum : null;
            } catch {
              // One holding another origin's pictures can't be read, and
              // neither can a strip once it has been drawn there.
              state.one = state.all = null;
              return null;
            }
          }
          // Whether the picture is light behind the clock, or null when it
          // isn't what shows there. A picture may name its colour only until
          // it has drawn, or never.
          function backdrop() {
            if (!uncovered()) return null;
            const style = getComputedStyle(state.active);
            if (style.visibility !== 'visible' || style.opacity !== '1') return null;
            const colour = solid(rgb(style.backgroundColor)) ?? drawn();
            return colour && 0.2126 * colour[0] + 0.7152 * colour[1] + 0.0722 * colour[2] > 0.55 * 255;
          }
          if (!state.resize) {
            const changed = () => {
              const light = backdrop();
              if (light === state.light) return;
              state.light = light;
              window.webkit.messageHandlers.edenPicture.postMessage(null);
            };
            // Panels can slide over a stationary picture without changing
            // layout. Sample only while it fills the screen, at the same
            // rate as the page colour. Only crossings reach the app.
            state.track = canvas => {
              if (state.active === canvas) return;
              state.active = canvas;
              clearInterval(state.timer);
              if (canvas) state.timer = setInterval(() => {
                if (!document.hidden) changed();
              }, wait);
            };
            state.resize = new ResizeObserver(entries => {
              if (!state.active || !fillsScreen(state.active))
                state.track(entries.find(e => fillsScreen(e.target))?.target);
              changed();
            });
          }
          for (const canvas of art) state.resize.observe(canvas);
          state.track(Array.from(art).find(fillsScreen));
          picture = state.light = backdrop();
        }
      }
      var w = window.innerWidth, picks = [6, w / 2, w - 6], seen = {}, left = null;
      for (var i = 0; i < picks.length; i++) {
        var c = bg(document.elementFromPoint(picks[i], 1));
        if (i === 0) left = c;
        if (c) { seen[c] = (seen[c] || 0) + 1; if (seen[c] > 1) return { colour: c, darkened, cover, picture }; }
      }
      return { colour: left || bg(document.body) || bg(document.documentElement), darkened, cover, picture };
    })
    """

    /// "rgb(1, 2, 3)" or "rgba(1, 2, 3, 0.9)" as a colour; nil for one too
    /// clear to stand behind the clock.
    static func colour(css: String, darkened: Bool = false) -> UIColor? {
        guard let open = css.firstIndex(of: "("), let close = css.lastIndex(of: ")") else { return nil }
        let pieces = css[css.index(after: open)..<close].split(separator: ",")
        let parts = pieces.compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        // Every part a number, or no colour: one that didn't read would move
        // the others along.
        guard parts.count == pieces.count, parts.count >= 3, (parts.count > 3 ? parts[3] : 1) > 0.5 else { return nil }
        // The CSS colour is read before the filter. Inversion followed
        // by a half turn of hue shifts all three channels by the same amount.
        let light = 0.213 * parts[0] + 0.715 * parts[1] + 0.072 * parts[2]
        let offset = darkened ? 255 - 2 * light : 0
        func channel(_ n: Double) -> CGFloat { min(255, max(0, n + offset)) / 255 }
        return UIColor(red: channel(parts[0]), green: channel(parts[1]), blue: channel(parts[2]), alpha: 1)
    }

    /// Whether `color`, resolved already, is light enough that dark writing
    /// reads on it; nil for one too clear to tell.
    private static func isLight(_ color: UIColor?) -> Bool? {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard let color, color.getRed(&red, green: &green, blue: &blue, alpha: &alpha),
              alpha > 0.5 else { return nil }
        return 0.2126 * red + 0.7152 * green + 0.0722 * blue > 0.55
    }

    /// Where the page is scrolled to, as a fraction of how far it goes: in
    /// hundredths, so a scroll changes it only now and then.
    private func scrolled(_ scroll: UIScrollView) {
        let range = scroll.contentSize.height + scroll.contentInset.bottom - scroll.bounds.height
        let fraction = range > 0 ? (min(1, max(0, scroll.contentOffset.y / range)) * 100).rounded() / 100 : 0
        if fraction != readFraction { readFraction = fraction }
        let step = DeviceTabs.Page.scroll(fraction)
        if step != readStep { readStep = step }
        // What is at the top changes as the page scrolls under the clock,
        // however it scrolls: a finger, a tap on the status bar, an anchor.
        readEdge(force: false)
    }

    /// A page from another device, shown as it was left there: now, when
    /// this tab is already showing it, else once it has come in.
    func carry(on arrival: Arrival) {
        guard let built, !built.isLoading, url.map(History.identity(for:)) == History.identity(for: arrival.page) else {
            self.arrival = arrival
            return
        }
        let page = generation
        Task { await arrive(arrival, on: page) }
    }

    /// Its article, if it was being read so and isn't yet, then as far
    /// down, and said — only while `page` (Tab.generation) is still the one
    /// showing.
    private func arrive(_ arrival: Arrival, on page: Int) async {
        guard generation == page else { return }
        if arrival.reading, !isReading, let browser {
            _ = await toggleReading(twins: browser.settings.readsTwins)
            // Somewhere else by now: nothing to carry on with, nor to say.
            guard generation == page else { return }
        }
        guard let scroll = arrival.scroll else {
            browser?.announce("Continued from \(arrival.from)", symbol: "laptopcomputer.and.iphone")
            return
        }
        await scrollTo(scroll, from: arrival.from)
    }

    /// As far down as it was read there, and said.
    private func scrollTo(_ scroll: Double, from device: String) async {
        guard let built else { return }
        let script = "window.scrollTo(0, \(scroll) * Math.max(0, document.documentElement.scrollHeight - window.innerHeight))"
        _ = try? await built.evaluateJavaScript(script, contentWorld: .page)
        browser?.announce(scroll > 0 ? "Continued from \(device) at \(Int((scroll * 100).rounded()))%" : "Continued from \(device)",
                          symbol: "laptopcomputer.and.iphone")
    }

    private func titleChanged(_ title: String) {
        self.title = title
        if !peeking, !isPrivate, let url, !title.isEmpty { browser?.history.retitle(url, title) }
    }
}

// MARK: - WebKit's questions

extension Tab: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        guard let url = navigationAction.request.url else { return (.cancel, preferences) }
        // In a link's preview a tap opens the preview; a link in it goes
        // nowhere.
        if peeking, navigationAction.navigationType == .linkActivated { return (.cancel, preferences) }
        let scheme = url.scheme?.lowercased() ?? ""
        // A link to another app — a phone number, a mail, the App Store — goes
        // to that app, as in Safari: only a link tapped in the page itself,
        // never a page or a frame sending itself there, and only once you say
        // so, since whatever the address carries goes to that app.
        if FieldGuide(url: url) == nil && !["http", "https", "about", "data", "blob"].contains(scheme) {
            let tapped = navigationAction.navigationType == .linkActivated
                && (navigationAction.targetFrame?.isMainFrame ?? true)
            // Not canOpenURL: it says no to any scheme the app doesn't list,
            // and opening one no app takes simply does nothing.
            if tapped, await Dialogs.openApp(url, from: navigationAction.sourceFrame, in: webView) {
                await UIApplication.shared.open(url)
            }
            return (.cancel, preferences)
        }
        // A link that says to download what it leads to (a[download]): a
        // file, whatever it is.
        if navigationAction.shouldPerformDownload {
            if peeking { return (.cancel, preferences) }
            await checkPopup(in: webView)
            return (.download, preferences)
        }
        // The main frame heading somewhere: the blocker on or off for that site.
        if navigationAction.targetFrame?.isMainFrame ?? true {
            if navigationAction.targetFrame?.isMainFrame == true, let host = url.host()?.lowercased(),
               let desktop = options(for: host).desktop ?? (browser?.settings.phone.desktop == true ? true : nil) {
                preferences.preferredContentMode = desktop ? .desktop : .mobile
            }
            submitting = (navigationAction.request.httpMethod ?? "GET").uppercased() != "GET"
            Shield.shared.tune(configuration.userContentController, for: url.host())
            Shield.shared.prepareResponse(for: url, in: webView)
        }
        return (.allow, preferences)
    }

    /// What the page can't show is downloaded, and so is what its site says
    /// is to be saved (Content-Disposition: attachment) — in a frame too, as
    /// a page fetching a file through a hidden one does. Something a frame
    /// can't show is the frame's own trouble, not a file to keep.
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async
        -> WKNavigationResponsePolicy {
        SessionCookies.shared.active(webView.configuration.websiteDataStore)
        let disposition = (navigationResponse.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        let attachment = disposition?.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("attachment") ?? false
        guard attachment || (navigationResponse.isForMainFrame && !navigationResponse.canShowMIMEType) else {
            return .allow
        }
        // Holding a link previews it without saving a file. Only opening
        // the link in a real tab can start a download.
        if peeking {
            if navigationResponse.isForMainFrame { previewIsFile = true }
            return .cancel
        }
        await checkPopup(in: webView)
        return .download
    }

    /// A script can write a whole page into a new window without changing
    /// its about:blank address. Only discard a blank document we know is
    /// empty. Check before WebKit hands us the download so it has a delegate
    /// as soon as it arrives.
    func checkPopup(in webView: WKWebView) async {
        guard opener != nil else { return }
        let empty = "document.body?.childElementCount === 0 && !document.body.textContent.trim() && !document.title"
        let discard = try? await webView.evaluateJavaScript(empty, contentWorld: Tab.world) as? Bool
        if discard != true {
            opener = nil
            keepsBlankPage = true
        }
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        handOver(download, from: webView)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        handOver(download, from: webView)
    }

    /// The page asked for turned out to be a file: Downloads takes it, and
    /// the tab shows what it showed before. A tab with nothing before goes
    /// back to its start page — or, opened by a page for the file alone,
    /// goes, the page that offered it in front again.
    private func handOver(_ download: WKDownload, from webView: WKWebView) {
        guard let browser else { return }
        let history = webView.backForwardList
        let current = history.currentItem?.url ?? (webView.url?.scheme == "about" ? webView.url : nil)
        let owner = returnFromDownload(to: current, hasPrevious: history.backItem != nil)
        browser.downloads.take(download, for: owner)
    }

    /// Keep the page in the saved session. Saving the file's address would
    /// start the download again on the next launch.
    func returnFromDownload(to previous: URL?, hasPrevious: Bool = false) -> Tab {
        // A script can open a blank window before giving it the file URL.
        // Keep a window that has a real page to go back to.
        let blank = previous?.scheme == "about" && previous?.path == "blank"
        let emptyPopup = opener != nil && !hasPrevious && blank
        let page = emptyPopup ? nil : previous ?? (keepsBlankPage ? URL(string: "about:blank") : nil)
        failure = nil
        url = page
        if page == nil {
            title = ""
            if opener == nil { browser?.returnToStart(self) }
        }
        browser?.tabChanged(self)
        // A private file belongs to the page that opened the empty window.
        // Closing the window would otherwise discard the download with it.
        guard page == nil, let opener, let browser, opener.browser === browser else { return self }
        Task { @MainActor [weak self] in
            guard let self, self.url == nil, self.browser === browser else { return }
            browser.closeEmptied(self, returningTo: opener)
        }
        return opener
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        failure = nil
        finishedPreview = nil
        heading = webView.url
        // Leaving: an article being looked for belongs to the page going.
        generation += 1
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        settled(webView)
        keepsBlankPage = false
        heading = nil
        committedHost = webView.url?.host()?.lowercased()
        mediaMuted = nil
        // Another page: whatever was being read, or picked from, was the
        // last one's.
        generation += 1
        isReading = false
        commits += 1
        shown = Curtain.host(of: webView.url).map { ShownPage(number: commits, host: $0) }
        // A new page is read from its top, whatever the last had come to.
        readFraction = 0
        readStep = 0
        // Its own colour at its top, not the last page's: read as it draws.
        edge = nil
        darkened = false
        viewportCoversScreen = false
        pictureIsLight = nil
        readEdge(force: true)
        browser?.pageChanged(in: self)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        SessionCookies.shared.loaded(webView.configuration.websiteDataStore)
        settled(webView)
        guard let url = webView.url else { return }
        self.url = url
        applyPageStyle()
        finishedPage(url, title: webView.title ?? "")
        guard !peeking else { return }
        browser?.tabChanged(self)
        if !isPrivate, !Store.testing, webView.window != nil, let browser, browser.isShown(self) {
            browser.learnedSearches.inspect(webView, at: url)
        }
        // Its card in the tab overview, as it shows now, once it has drawn:
        // not only the tab the overview is opened from has a fresh one.
        if webView.window != nil {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                _ = await self?.capture()
            }
        }
        if let arrival {
            self.arrival = nil
            // Only the page it was for: one gone to instead, or a load given
            // up for another, takes none of it.
            // Bound to this page as it finished, should another start before
            // it is carried on with.
            let page = generation
            if History.identity(for: url) == History.identity(for: arrival.page) { Task { await arrive(arrival, on: page) } }
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        settled(webView)
        failed(error, committed: false)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        settled(webView)
        failed(error, committed: true)
    }

    /// A load replaced by another, stopped by hand or turned into a
    /// download isn't a failure (PageFailure).
    private func failed(_ error: Error, committed: Bool) {
        guard let failure = PageFailure(error, asked: heading ?? url) else { return }
        heading = nil
        committedFailure = committed
        self.failure = failure
        // The address it was going to, in the bar and to type over, as the
        // page says.
        if let address = failure.address, address != url { url = address }
    }

    /// The page's process went: the page comes back rather than staying blank.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

extension Tab: WKUIDelegate {
    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        guard !peeking, let browser, browser.isShown(self) else { return .deny }
        let choice = browser.settings.phone
        switch type {
        case .camera: return choice.camera == .block ? .deny : .prompt
        case .microphone: return choice.microphone == .block ? .deny : .prompt
        case .cameraAndMicrophone:
            return choice.camera == .block || choice.microphone == .block ? .deny : .prompt
        @unknown default: return .deny
        }
    }

    /// A page opening a window — a link with target=_blank, or window.open —
    /// gets a tab of its own, beside this one, with WebKit's configuration
    /// so it keeps its opener (a sign-in pop-up reports back that way).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        browser?.adopt(configuration: configuration, request: navigationAction.request, from: self)?.webView
    }

    /// window.close() from a page this tab's opener made.
    func webViewDidClose(_ webView: WKWebView) {
        browser?.close(self)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        await Dialogs.alert(message, from: frame, in: webView)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await Dialogs.confirm(message, from: frame, in: webView)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo) async -> String? {
        await Dialogs.prompt(prompt, defaultText: defaultText, from: frame, in: webView)
    }

    /// A link held down that the preview leaves to the system (one in a
    /// frame, or to another app): open it in a new tab, or a new private
    /// one, beside what WebKit offers itself.
    func webView(_ webView: WKWebView, contextMenuConfigurationFor elementInfo: WKContextMenuElementInfo)
        async -> UIContextMenuConfiguration? {
        guard let link = elementInfo.linkURL, Continuity.page(link) != nil else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] suggested in
            let newTab = UIAction(title: "Open in New Tab", image: UIImage(systemName: "plus.square.on.square")) { _ in
                guard let self else { return }
                self.browser?.newTab(url: link, private: self.isPrivate, select: false, after: self)
            }
            let newPrivate = UIAction(title: "Open in Private Tab", image: UIImage(systemName: "eye.slash")) { _ in
                guard let self else { return }
                self.browser?.newTab(url: link, private: true, select: false, after: self)
            }
            let inSplit = UIAction(title: "Open in Split View", image: UIImage(systemName: "rectangle.split.2x1")) { _ in
                guard let self, let browser = self.browser else { return }
                browser.open(browser.newTab(url: link, private: self.isPrivate, select: false, after: self), beside: self)
            }
            let room = self.map { $0.browser?.hasRoomBeside($0) == true } ?? false
            return UIMenu(children: [newTab] + (room ? [inSplit] : []) + [newPrivate] + suggested)
        }
    }
}

/// A tap, swipe or hardware key can start a fetch long after the page loaded.
/// Renew checks for this store alone, and give the page the address and the
/// keys if it is one of a split. Fail immediately so WebKit keeps the input.
private final class PageUse: UIGestureRecognizer {
    private let use: () -> Void

    init(_ use: @escaping () -> Void) {
        self.use = use
        super.init(target: nil, action: nil)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { used() }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) { used() }

    private func used() {
        state = .failed
        use()
    }
}
