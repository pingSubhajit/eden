import EdenCore
import SwiftUI

// A small window for a link from another app: the page, and a thin line over
// it with the site, Open in Eden and nothing else — to read and close, or
// to keep. Arc calls it Little Arc; the idea came to Eden as #227.
//
// Always on: a link from Mail opens here, not in the browser's window,
// whether the install is new or from before it was the default (#41).
//
// The page is a tab of its own, as a peek is (see Peek.swift), only in a
// window of its own: Open in Eden moves it into the browser's row, where
// the space on screen is, loaded as it is and nothing loaded twice.
//
// It comes alone. The browser's window stays where it was — closed, in the
// Dock, behind another app — until Open in Eden asks for it (see
// Links.little).

@MainActor
final class LittleWindow: NSObject, NSWindowDelegate {
    /// Open ones, each until it is closed or kept.
    private static var open: [LittleWindow] = []

    /// The opener can switch spaces while this page stays put.
    let loadedSpace: UUID
    let tab: Tab
    /// The browser it was opened for: the planet for ⌃Tab when no window is in front.
    private weak var browser: Browser?
    private let window: NSWindow
    private var kept = false
    /// Placed a step down from another one, not where anybody put it: the
    /// place is not worth keeping until it is moved or resized. Closed in
    /// any order, a stack of them walked the kept place across the screen.
    private var cascaded = false
    /// What it says for a moment at its foot: "Address copied".
    /// Its passing messages, as the browser's window has them (Toasts).
    private let toasts = Toasts()
    /// No smaller than this, by hand or from a kept place.
    private static let smallest = NSSize(width: 420, height: 320)

    /// A link from another app, in a small window in front of it.
    /// `front: false` makes it without showing it — for the bench, which
    /// must never put a window on screen.
    static func show(_ url: URL, for browser: Browser, front: Bool = true) {
        let tab = Tab(configuration: Web.configuration(space: browser.spaceID))
        browser.prepare(tab)
        tab.go(to: url)
        show(tab, for: browser, front: front)
    }

    /// A page already made for it: a new window a small window's page asked
    /// for (see Browser's createWebViewWith), which WebKit loads itself.
    static func show(_ tab: Tab, for browser: Browser, space: UUID? = nil, front: Bool = true) {
        // Not in the row until kept: extensions are told of it here, as of a
        // peek (see Extensions.openedAside).
        if #available(macOS 15.4, *) { Extensions.shared.openedAside(tab) }
        let little = LittleWindow(tab: tab, browser: browser, loaded: space ?? browser.spaceID)
        // A step down and in from the newest one on screen, so that five
        // links from Mail are five windows you can see are there, not one
        // on top of four.
        if let last = open.last(where: { $0.window.isVisible }) {
            little.window.cascadeTopLeft(from: last.window.cascadeTopLeft(from: .zero))
            little.cascaded = true
        }
        open.append(little)
        watchKeys()
        watch()
        // Never a test run's in front: a probe started hidden stays off every screen.
        guard front, !Store.testing else { return }
        // On the desktop you are on, another app's full screen too (see
        // `behavior`), never a switch to the desktop Eden last had.
        little.window.makeKeyAndOrderFront(nil)
        little.came(over: StayBehind.takeCameOver())
        // This window alone: the browser's stay behind the app it came
        // from, and asked again if that app didn't hand the front over.
        Links.comeForward(alone: true)
    }

    /// The small windows open now, newest last — for the bench.
    static var all: [LittleWindow] { open }

    /// Closed as its button closes it — for the bench.
    func close() { window.performClose(nil) }

    /// Its window, for the bench to press keys on, and what its foot says.
    var windowNumber: Int { window.windowNumber }
    var said: String? { toasts.current?.text }

    /// The small window a key was pressed in, if it was one.
    static func owning(_ window: NSWindow?) -> LittleWindow? {
        guard let window else { return nil }
        return open.first { $0.window === window }
    }

    /// The small window a tab is the page of, if it is one's.
    static func holding(_ id: Tab.ID) -> LittleWindow? {
        open.first { $0.tab.id == id }
    }

    /// The small windows' tabs as the Mac stacks their windows, the one in
    /// front first; any never shown after them, newest first. The browser's
    /// switcher shows them in this order, beside its tabs.
    static var stacked: [Tab.ID] {
        // The Mac lists windows it has never shown too, oldest first: only
        // the ones on screen have a place in the stack.
        let stack = NSApp.orderedWindows.filter(\.isVisible)
        let depth = { (little: LittleWindow) in stack.firstIndex { $0 === little.window } ?? stack.count }
        return open.reversed().enumerated()
            .sorted { (depth($0.element), $0.offset) < (depth($1.element), $1.offset) }
            .map(\.element.tab.id)
    }

    /// ⌃Tab in a small window: the browser's switcher as it looks from
    /// here, the tabs as the planet and the small windows as its moons,
    /// walked from this moon. One for all of them, so the moons' order is
    /// the same whichever one it starts in; it shows over the one it started
    /// in, its home.
    static let switcher = TabSwitcher()

    /// The browser whose tabs are the planet for this gesture: the window
    /// in front, as Open in Eden takes.
    private(set) static weak var planet: Browser?

    /// The last one brought forward on a test run, which never puts one
    /// on a screen — for the bench.
    private(set) static var fronted: Tab.ID?

    /// In front, with the keys, as a click on it would leave it.
    func front() {
        guard !Store.testing else { return LittleWindow.fronted = tab.id }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if let app = StayBehind.takeCameOver() { came(over: app) }
        Links.comeForward(alone: true)
    }

    /// The app it was opened over for a link, to hand the front back to
    /// when it closes: closed, the Mac made the browser's window key and
    /// brought it over the app you were in. Nil once a browser window has
    /// been used meanwhile, and for one opened from inside Eden: closing it
    /// then leaves Eden as it is.
    private(set) var cameOver: pid_t?
    private var cameOverAt: TimeInterval = 0

    /// Opened over `app`, now or at `at` (the system's uptime).
    func came(over app: pid_t?, at: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        cameOver = app
        cameOverAt = at
    }

    /// A browser window made key: you went to the browser, so a small
    /// window closed after that leaves Eden in front. Made key `byHand`, by
    /// a click or a key, that is so at once; otherwise only once the moment
    /// the small window comes in is past, when macOS may make the browser's
    /// window key on its way (see StayBehind).
    static func browserWindowBecameKey(byHand: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        for little in open where little.cameOver != nil && (byHand || now - little.cameOverAt >= StayBehind.window) {
            little.cameOver = nil
        }
    }

    /// Whether the event a window was made key in is a hand's: a press or a
    /// key, as a click on the window or ⌘` to it is. macOS making the main
    /// window key as it activates the app comes with neither.
    nonisolated static func byHand(_ event: NSEvent.EventType?) -> Bool {
        guard let event else { return false }
        return [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown].contains(event)
    }

    /// Whom closing a small window hands the front back to: the app it came
    /// over, when it is the window in use (in front, with the keys), no
    /// other small window is on screen to take the keys, and the browser
    /// wasn't used meanwhile (`cameOver` is nil then). Nil leaves the front
    /// to the Mac, which gives it to Eden's next window.
    nonisolated static func handBack(cameOver: pid_t?, own: pid_t, inUse: Bool, othersShown: Bool) -> pid_t? {
        guard let cameOver, cameOver != own, inUse, !othersShown else { return nil }
        return cameOver
    }

    /// The app handed the front on a test run, which activates nothing —
    /// for the bench.
    private(set) static var handedBack: pid_t?

    /// Closed by its button, ⌘W, Escape or a swipe back (not Open in Eden,
    /// which closes it without asking): the app it came over goes back in
    /// front, before the Mac can bring the browser's window over it.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let others = LittleWindow.open.contains { $0 !== self && $0.window.isVisible && !$0.window.isMiniaturized }
        let inUse = Store.testing || (NSApp.isActive && window.isKeyWindow)
        guard let pid = LittleWindow.handBack(cameOver: cameOver, own: ProcessInfo.processInfo.processIdentifier,
                                              inUse: inUse, othersShown: others)
        else { return true }
        cameOver = nil
        guard !Store.testing else {
            LittleWindow.handedBack = pid
            return true
        }
        guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else { return true }
        // Its own front window only, as it was: never all of its windows.
        NSApp.yieldActivation(to: app)
        app.activate(options: [])
        return true
    }

    /// How it sits among the Mac's desktops: over whatever is on screen,
    /// another app in full screen included, as the floating video does. A
    /// plain window could only open on a desktop of its own: over an app in
    /// full screen, macOS slid away to the desktop, and closed there, the
    /// app you were in seemed gone until the Dock brought it back. It moves
    /// to the desktop you are on whenever it is made active, not only as it
    /// is ordered in, so Eden made the app in front a moment later never
    /// slides you to another desktop to show it. Such a window can't go full
    /// screen or into Split View itself, where it would stop answering; the
    /// green button zooms it, and Open in Eden (⌘O) is the way to a whole
    /// window.
    nonisolated static let behavior: NSWindow.CollectionBehavior = [.fullScreenAuxiliary, .fullScreenDisallowsTiling, .moveToActiveSpace]

    /// The card the switcher is on, or the one clicked: a small window
    /// forward, or a tab in its browser window.
    static func commit(picking id: Tab.ID? = nil) {
        guard let target = switcher.finish(picking: id) else { return }
        if let little = holding(target) { little.front() } else { planet?.bringForward(target) }
    }

    /// Letting go of ⌃, and a click while the switcher is up, in whichever
    /// small window it is up in. The browser windows' own monitors hear
    /// these too, and leave them: a small window isn't theirs.
    private static var watching: [Any] = []

    private static func watch() {
        guard watching.isEmpty else { return }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .leftMouseDown], handler: { event in
            guard switcher.active, let little = owning(event.window), switcher.home == little.tab.id
            else { return event }
            if event.type == .flagsChanged {
                if !ShortcutStore.shared.recentHeld(event.modifierFlags) { commit() }
                return event
            }
            // As in a browser window (Browser.clickTabSwitcher): ⌃ is held,
            // and a ⌃-click is a right-click to AppKit, so the switcher
            // takes the click before any view does.
            guard let height = little.window.contentView?.bounds.height else { return event }
            let at = event.locationInWindow
            return switcher.click(at: CGPoint(x: at.x, y: height - at.y)) { commit(picking: $0) } ? nil : event
        }) {
            watching.append(monitor)
        }
        watching.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { switcher.cancel() } })
        watching.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let window, Browsers.isBrowserWindow(window) else { return }
                let hand = byHand(NSApp.currentEvent?.type)
                // Chosen by hand: it stays where it was put, not sent back
                // behind the app the link came from.
                if hand { StayBehind.chosen() }
                browserWindowBecameKey(byHand: hand)
            }
        })
    }

    static func rehome(in space: UUID) {
        for little in open where little.loadedSpace == space {
            guard !little.tab.shy, little.tab.address.flatMap({ Browser.extensionHost(of: $0) }) == nil else { continue }
            little.tab.rehome(in: space, signInsChanged: true)
            little.tab.wake()
        }
    }

    private init(tab: Tab, browser: Browser, loaded: UUID) {
        loadedSpace = loaded
        self.tab = tab
        self.browser = browser
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        super.init()
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        // No picture of it for macOS's state restoration (see ContentView's
        // dress): a small window is never brought back that way.
        window.disableSnapshotRestoration()
        window.minSize = Self.smallest
        window.collectionBehavior = Self.behavior
        if let frame = Self.remembered {
            window.setFrame(frame, display: false)
        } else {
            window.center()
        }
        window.delegate = self
        let id = tab.id
        window.contentView = NSHostingView(rootView: LittleView(tab: tab, toasts: toasts, keep: { [weak self] in self?.keep() })
            .overlay {
                TabSwitcherOverlay(
                    switcher: LittleWindow.switcher,
                    tab: { id in LittleWindow.holding(id)?.tab ?? LittleWindow.planet?.tabs.first { $0.id == id } },
                    current: id, host: id,
                    pick: { LittleWindow.commit(picking: $0) }
                )
            })
        // Back from the page it opened on is back to before it opened: a
        // swipe closes it (see PageView.leave).
        tab.leave = { [weak self] in self?.close() }
        // A zoom said at this window's foot, not the browser's behind it,
        // where Browser.prepare pointed it; kept, the tab is prepared again
        // and says it there.
        tab.onZoom = { [weak toasts] _, value in
            toasts?.show(Toast("\(Int((value * 100).rounded()))%", symbol: "plus.magnifyingglass", key: "zoom"))
        }
    }

    /// Its own key monitor. A browser window's (see ContentView.watchKeys)
    /// hands it these too, but a link that launched the app has no browser
    /// window to lend one any more, and ⌘W went on to close a tab in a
    /// window nobody could see.
    private static var keys: Any?

    private static func watchKeys() {
        guard keys == nil else { return }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            owning(event.window)?.take(event) == true ? nil : event
        }
    }

    /// Its keys, before the browser's: ⌃Tab goes to the other small
    /// windows, ⌘O keeps it, Escape and ⌘W close it, and the page's own
    /// commands — copying its address, reloading it, zooming it — act on
    /// this page, on whatever keys Settings › Shortcuts gives them.
    /// Left to the menus, they acted on the browser's tab, in a window
    /// behind this one or none, and said so there if anywhere. Everything
    /// else is the page's.
    func take(_ event: NSEvent) -> Bool {
        if let combo = KeyCombo(event: event) {
            let keys = ShortcutStore.shared
            if combo == keys.key(for: "tabs.copyAddress") { copy(markdown: false); return true }
            if combo == keys.key(for: "tabs.copyMarkdown") { copy(markdown: true); return true }
            if combo == keys.key(for: "view.reload") { tab.reload(fromOrigin: false); return true }
            if combo == keys.key(for: "view.reloadOrigin") { tab.reload(fromOrigin: true); return true }
            // By the same factor as the browser's window, and remembered
            // for the site the same way (see Tab.magnify).
            if combo == keys.key(for: "view.zoomIn") { tab.magnify(by: 1.1); return true }
            if combo == keys.key(for: "view.zoomOut") { tab.magnify(by: 1 / 1.1); return true }
            if combo == keys.key(for: "view.actualSize") { tab.resetZoom(); return true }
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.shortcutCharacters
        let switcher = LittleWindow.switcher
        // ⌃Tab, or the key Settings › Shortcuts gave the switcher.
        if let backwards = ShortcutStore.shared.recentSwitch(event) {
            // A Tab held down doesn't race through them.
            guard !event.isARepeat else { return true }
            if !switcher.active {
                let browser = Browsers.front ?? self.browser
                LittleWindow.planet = browser
                switcher.partners = browser?.switcherPartners ?? [:]
            }
            switcher.step(fromMoon: tab.id, moons: LittleWindow.stacked,
                          planet: LittleWindow.planet?.switcherPlanet ?? [], backwards: backwards)
            return true
        }
        // While the switcher is up, ⌃ and the arrows move through it; any
        // other key puts it away. Escape does nothing else: it would close
        // this window too, on the way out of the switcher.
        if switcher.active {
            if ShortcutStore.shared.recentOnly(flags) {
                let direction: TabSwitcher.Direction? = switch event.keyCode {
                case 123: .left
                case 124: .right
                case 125: .down
                case 126: .up
                default: nil
                }
                if let direction {
                    switcher.move(direction)
                    return true
                }
            }
            // ⌃W, ⌃R, ⌃M, ⌃O on the card picked, a moon or a tab, when
            // Settings › Tabs has them on.
            if Shared.prefs.switcherKeys, let action = TabSwitcher.Action(event), let id = switcher.selectedID {
                guard !event.isARepeat else { return true }
                if let little = LittleWindow.holding(id) {
                    little.act(action, in: switcher)
                } else {
                    LittleWindow.planet?.act(action, onCard: id, in: switcher)
                }
                return true
            }
            switcher.cancel()
            if event.keyCode == 53 { return true }
        }
        if event.keyCode == 53 && flags.isEmpty || key == "w" && flags == .command {
            window.performClose(nil)
            return true
        }
        if key == "o" && flags == .command {
            keep()
            return true
        }
        return false
    }

    /// A letter pressed on this window's card in a switcher (see
    /// TabSwitcher.Action): closed, reloaded, muted, or kept in the row.
    func act(_ action: TabSwitcher.Action, in switcher: TabSwitcher) {
        switch action {
        case .close:
            switcher.remove(tab.id)
            close()
        case .reload:
            tab.reload()
        case .mute:
            tab.toggleMute()
            switcher.redraw()
        case .keep:
            // Going to it in the row: nothing left to switch between here.
            switcher.cancel()
            keep()
        }
    }

    /// Its page's address on the pasteboard, plain or as a Markdown link,
    /// said at the foot of the window as the browser's window says it.
    private func copy(markdown: Bool) {
        guard let url = tab.address else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown ? Browser.markdownLink(tab.label, url) : url.absoluteString, forType: .string)
        toasts.show(Toast(markdown ? "Link copied" : "Address copied", look: .done))
    }

    /// Into the browser's row, after the tab on screen (never among the
    /// pins), and in front; the small window goes. The one time a link in
    /// a small window brings the browser's window: the window in front, or
    /// one brought back for it.
    func keep() {
        let browser = Browsers.ensureWindow()
        kept = true
        // In the row, back from the first page goes nowhere, as any tab's.
        tab.leave = nil
        // As a tab moved from another window is: this window's delegate,
        // and this window's space, with its sign-ins.
        browser.receive(tab)
        window.close()
        guard let front = browser.window else { return }
        // Put away in the Dock, it stayed there (#95).
        if front.isMiniaturized { front.deminiaturize(nil) }
        front.makeKeyAndOrderFront(nil)
    }

    /// Stepping away puts the switcher away, and makes this the one ⌃Tab
    /// comes back to first.
    func windowDidResignKey(_ notification: Notification) {
        let switcher = LittleWindow.switcher
        if switcher.home == tab.id { switcher.cancel() }
        guard !kept else { return }
        switcher.left(tab, alive: Set(LittleWindow.open.map(\.tab.id)))
    }

    /// The last place used, given back only while a screen still shows most
    /// of it, as the floating video's is: a screen removed since the last
    /// visit must not strand the next link off screen.
    private static var remembered: NSRect? {
        guard let text = Store.settings.string(forKey: "little.frame") else { return nil }
        let frame = NSRectFromString(text)
        guard [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite),
              frame.width >= smallest.width, frame.height >= smallest.height else { return nil }
        return NSScreen.screens.contains {
            let seen = $0.visibleFrame.intersection(frame)
            return !seen.isNull && seen.width * seen.height > 0.6 * frame.width * frame.height
        } ? frame : nil
    }

    /// Not in full screen: the screen's whole size, given back to a window
    /// that is not in full screen, covered the menu bar.
    private func rememberFrame() {
        guard !window.styleMask.contains(.fullScreen) else { return }
        Store.settings.set(NSStringFromRect(window.frame), forKey: "little.frame")
    }

    func windowDidMove(_ notification: Notification) {
        guard window.isVisible else { return }
        cascaded = false
        rememberFrame()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        cascaded = false
        rememberFrame()
    }

    func windowWillClose(_ notification: Notification) {
        if !cascaded { rememberFrame() }
        if LittleWindow.switcher.home == tab.id { LittleWindow.switcher.cancel() }
        tab.leave = nil
        if !kept { tab.close() }
        LittleWindow.open.removeAll { $0 === self }
    }
}

/// The page, and the line over it: the site, and Open in Eden when there
/// is somewhere to keep it (an extension's popup window has no such button).
struct LittleView: View {
    @ObservedObject var tab: Tab
    /// Its window's line at the foot; an extension's popup has none.
    var toasts: Toasts? = nil
    let keep: (() -> Void)?
    /// The browser whose window this is, for the accounts under a sign-in
    /// box and the code card, laid over the page (CardsOverPage); none for
    /// a window that has no such list.
    var cards: Browser? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                // Room for the window's own buttons, which sit on this line.
                Spacer().frame(width: 64)
                Spacer(minLength: 0)
                Text(site)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                    // The end of a long name is the part that counts: the
                    // registrable domain, which a cut tail would lose.
                    .truncationMode(.head)
                Spacer(minLength: 0)
                if let keep {
                    Pill("Open in Eden", action: keep)
                        .help("Open in Eden   ⌘O")
                } else {
                    Spacer().frame(width: 64)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            ZStack {
                WebStage(page: tab.built ?? tab.web)
                if let cards { CardsOverPage(browser: cards, tab: tab.id) }
                // A page that never came says so, with Try again, as in a tab.
                if let failure = tab.failure {
                    Trouble(message: failure, button: tab.retryTitle) { tab.reload() }
                        .transition(.opacity)
                }
                Swiping(pulling: tab.pulling)
            }
            .animation(Motion.quick, value: tab.failure)
        }
        .background(Palette.ground)
        .overlay(alignment: .top) { if let toasts { ToastHost(toasts, top: 12) } }
        .ignoresSafeArea()
    }

    /// The page on screen — not one still on its way, which a page can
    /// start and never finish — named as the site, or as what it is when
    /// it isn't a website, and marked when it came over plain http. Only
    /// what has arrived (`committed`): the address a pop-up was asked to
    /// open is not on screen until its page is. A page with nothing of its
    /// own yet, about:blank or blob:, is its opener's, and named as that.
    private var site: String {
        let arrived = tab.committed.flatMap { url -> URL? in
            ["about", "blob"].contains(url.scheme?.lowercased() ?? "") ? nil : url
        }
        guard let url = arrived ?? opened else { return "" }
        switch url.scheme?.lowercased() {
        case "https": return SiteName.of(url)
        case "http": return "Not secure — " + SiteName.of(url)
        case "chrome-extension", "webkit-extension": return "Extension page"
        default: return url.absoluteString == "about:blank" ? "" : "Not a website"
        }
    }

    /// What the tab that opened this one has on screen.
    private var opened: URL? {
        guard let id = tab.opener else { return nil }
        return Browsers.all.lazy.flatMap { $0.tabs }.first { $0.id == id }?.committed
    }
}

/// A website's sized pop-up or an extension's popup window: the
/// browser's tab on screen as the small window shows a page, the site over
/// it. Its tabs, checks and passwords are the browser's, as in any window.
struct PopupWindowView: View {
    @ObservedObject var browser: Browser

    var body: some View {
        if let tab = browser.active {
            LittleView(tab: tab, toasts: browser.toasts, keep: nil, cards: browser).id(tab.id)
                .overlay(alignment: .bottom) {
                    VStack(spacing: 8) {
                        if let ask = browser.asking {
                            if ask.screen { ScreenQuestion(browser: browser, ask: ask) }
                            else { CaptureQuestion(browser: browser, ask: ask) }
                        }
                        if let offer = browser.offering { PasswordOffer(browser: browser, offer: offer) }
                    }
                    .padding(12)
                }
        } else {
            Palette.ground
        }
    }
}
