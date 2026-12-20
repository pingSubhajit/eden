import SwiftUI
import WebKit

// A peek at a link: the chosen click opens its page in a panel
// over the one you are reading, which stays where it was underneath. Escape,
// a click beside the panel or its cross puts it away; its other button keeps
// it, as a tab beside this one, loaded as it is.
//
// Settings › Keyboard & Mouse chooses the click or turns peeking off.
// Shift-click unless changed.
//
// The page is a tab of its own, only not in the row: keeping it is moving
// it there, with nothing loaded twice.
//
// Each tab keeps its own peek. Going to another tab sets the peek aside
// (waitingPeeks), where its page plays nothing and loads nothing, and coming
// back puts it up again as it was left: the same page, scrolled where it
// was. Closing the tab, putting it to sleep, or sending it to another window
// or space lets its peek go; so does a peek left waiting for as long as a
// tab sleeps after (see dropIdlePeeks).

/// A peek set aside while its tab is off screen (Browser.waitingPeeks).
struct WaitingPeek {
    let page: Tab
    /// When its tab was left.
    let since: Date
    /// Its page was still loading when it was set aside, and was stopped
    /// there: it loads again when it is back.
    let cut: Bool
    /// Where its page was on its way to as it was set aside, or asked to go
    /// by itself while it waited (a script, a refresh), turned down then:
    /// it goes there when it is back.
    var goes: URL? = nil
}

extension Browser {
    /// Up over the page: the peek's tab, or either page of its pair, is on
    /// screen. One whose tab is off screen waits (see followPeek), so this
    /// is false only in passing.
    var peekInFront: Bool {
        guard peekTab != nil else { return false }
        guard let peekFrom else { return true }
        return visibleTabIDs.contains(peekFrom)
    }

    /// Every peeked page the window keeps: the one up, and those waiting on
    /// their tabs.
    var allPeekPages: [Tab] {
        [peekTab].compactMap { $0 } + waitingPeeks.values.map(\.page)
    }

    /// The peek a tab holds, up over it or waiting on it: what its row and
    /// its square wear.
    func peekPage(for tab: Tab) -> Tab? {
        peekFrom == tab.id ? peekTab : waitingPeeks[tab.id]?.page
    }

    /// The peeked page a web view is, up or waiting.
    func peekPage(of webView: WKWebView) -> Tab? {
        allPeekPages.first { $0.built === webView }
    }

    /// Whether a page is a peek waiting on a tab that isn't on screen.
    func peekWaits(_ page: Tab) -> Bool {
        waitingPeeks.values.contains { $0.page === page }
    }

    /// Told whenever the tab in front, the pairs or Split View change. The
    /// peek up over a tab gone off screen waits on it, and the one waiting
    /// on the tab come to is put up again: the page in front first, then
    /// the other page of its pair. A peek is out of sight only while it
    /// waits, so it plays and hears nothing then: its video and sound wait,
    /// its camera and microphone are muted, and all of it goes on when it is
    /// up again, with any question it asked meanwhile (see ask(from:)).
    func followPeek() {
        if let from = peekFrom, peekTab != nil {
            let comes = activeID.map { $0 != from && waitingPeeks[$0] != nil } ?? false
            if comes || !visibleTabIDs.contains(from) { setPeekAside() }
        }
        if peekTab == nil,
           let id = ([activeID].compactMap { $0 } + (activeSplit?.tabs ?? [])).first(where: { waitingPeeks[$0] != nil }) {
            bringBackPeek(for: id)
        }
        guard let page = peekTab else { return }
        let shown = peekInFront
        if let web = page.built {
            web.setAllMediaPlaybackSuspended(!shown) {}
            // A view out of its window goes on capturing (see Tab.close).
            // Eden mutes capture nowhere else, so unmuting gives back
            // only what this took.
            let from: WKMediaCaptureState = shown ? .muted : .active
            let to: WKMediaCaptureState = shown ? .active : .muted
            if web.cameraCaptureState == from { web.setCameraCaptureState(to) {} }
            if web.microphoneCaptureState == from { web.setMicrophoneCaptureState(to) {} }
        }
        if !shown {
            settleCapture(for: page)
            // Its question to share the screen too: never answered for a
            // peek out of sight.
            if let web = page.built { cancelDisplay(for: web) }
        }
        // Its page crashed while it was out of sight (pageProcessEnded): back now.
        if shown, page.stale { page.revive() }
        if shown, heldDialogs[page.id] != nil {
            DispatchQueue.main.async { [weak self] in
                self?.presentHeld(for: page.id) { $0.peekTab === page && $0.peekInFront }
            }
        }
    }

    /// The peek up set aside, waiting on its tab: its page stays open and
    /// scrolled where it was, held still. A page not there yet — its first
    /// load, a load or reload waiting its turn (LoadTurns), or on its way
    /// to another page — is stopped rather than left to load out of sight,
    /// and goes on when it is back (bringBackPeek). A page that has arrived
    /// and is only still fetching its pictures is left to: stopped, the
    /// only way to have them would be loading it again on the way back,
    /// and that would lose whatever was typed in it. A camera or microphone
    /// question up for it is answered no: left over the tab in front, it
    /// would pass for that tab's.
    private func setPeekAside() {
        guard let page = peekTab, let from = peekFrom else { return }
        let onItsWay = page.arriving && page.built?.isLoading == true
        let queued = page.built.map(LoadTurns.shared.waits) ?? false
        let cut = page.hollow || queued || onItsWay
        // On its way to another page than the one it is on (which a page
        // moving its own address along, pushState, moves too), that page is
        // where it goes when it is back, as a reload would load the one it
        // left. Not a form, which isn't sent again unseen as a plain visit.
        let leaving = page.built?.backForwardList.currentItem?.url
        let going = onItsWay && !page.askedForm ? page.built?.url.flatMap { $0 == leaving ? nil : $0 } : nil
        // A form on its way, stopped, leaves the page it was sent from as
        // it was, still filled in, to send again: loaded again on the way
        // back, it would lose what was typed.
        let again = cut && !(onItsWay && page.askedForm && !page.hollow)
        // Stopping moves the page's load on, so a load still waiting for
        // its turn finds it isn't wanted any more.
        if cut { page.stop() }
        if let web = page.built {
            web.setAllMediaPlaybackSuspended(true) {}
            if web.cameraCaptureState == .active { web.setCameraCaptureState(.muted) {} }
            if web.microphoneCaptureState == .active { web.setMicrophoneCaptureState(.muted) {} }
        }
        settleCapture(for: page)
        // Its question to share the screen too: never answered for a peek
        // out of sight.
        if let web = page.built { cancelDisplay(for: web) }
        withAnimation(Motion.quick) {
            waitingPeeks[from] = WaitingPeek(page: page, since: Date(), cut: again, goes: going)
            peekTab = nil
            peekFrom = nil
        }
    }

    /// The peek waiting on a tab, up again over it (see setPeekAside).
    /// followPeek, which calls this, lets its media and capture go on.
    private func bringBackPeek(for id: Tab.ID) {
        guard let waiting = waitingPeeks[id] else { return }
        withAnimation(Motion.quick) {
            waitingPeeks[id] = nil
            peekTab = waiting.page
            peekFrom = id
        }
        // A page that crashed meanwhile loads again in followPeek.
        guard !waiting.page.stale else { return }
        if let url = waiting.goes { waiting.page.go(to: url) } else if waiting.cut { waiting.page.reload() }
    }

    /// Whether a navigation a page asked for is turned down because it is a
    /// peek waiting on its tab, which loads nothing out of sight. Where its
    /// own page was going is kept for when it is back, only for a page to
    /// visit: a plain GET in its main frame, not a download, a reload, or a
    /// step back or forward, which a visit there would turn into a new page
    /// on top of the history. A frame within it keeps what it shows, rather
    /// than the whole page loading again on the way back for an advert that
    /// turned over; a form a script sends unseen isn't sent.
    func holdsBack(_ webView: WKWebView, _ action: WKNavigationAction) -> Bool {
        guard let id = waitingPeeks.first(where: { $0.value.page.built === webView })?.key else { return false }
        let visit = !action.shouldPerformDownload && action.targetFrame?.isMainFrame == true
            && ![.backForward, .reload, .formResubmitted].contains(action.navigationType)
            && (action.request.httpMethod ?? "GET").uppercased() == "GET"
        if visit, let url = action.request.url { waitingPeeks[id]?.goes = url }
        return true
    }

    /// Out of the way before a new peek opens over `tab`: one up over it, or
    /// waiting on it, is replaced; one up over the other page of its pair
    /// waits on that page.
    private func makeRoomForPeek(over tab: Tab) {
        if peekTab != nil {
            if let from = peekFrom, from != tab.id { setPeekAside() } else { closePeek() }
        }
        if let waiting = waitingPeeks.removeValue(forKey: tab.id) { letGo(waiting.page) }
    }

    /// A plain middle click from MiddleRelay. Eden keeps one panel per
    /// tab, so a link in the panel itself goes into that panel's history.
    func middlePeeks(_ url: URL, from tab: Tab) -> Bool {
        guard prefs.peeksLinks, prefs.peekClick == .middle, Self.peekable(url) else { return false }
        if peekInFront {
            guard tab === peekTab else { return false }
            tab.go(to: url)
        } else {
            guard tabs.contains(where: { $0 === tab }) else { return false }
            peek(url, from: tab)
        }
        return true
    }

    /// A link from a tab in the row.
    func peek(_ url: URL, from tab: Tab) {
        makeRoomForPeek(over: tab)
        if tab.pin != nil, let host = url.host()?.lowercased() { tab.peeked = (Vault.registrable(host), Date()) }
        // On the window's space, as the other new tabs are, so a peek has the
        // same sign-ins as the tab it came from rather than the front
        // window's; a private tab's peek is private, with a store of its own.
        let page = Tab(shy: tab.shy,
                       configuration: tab.shy ? Web.configuration(shy: true) : Web.configuration(space: spaceID))
        prepare(page)
        page.go(to: url)
        // Not in the row, so extensions are told of it here (see openedAside).
        if #available(macOS 15.4, *) { Extensions.shared.openedAside(page) }
        withAnimation(Motion.settle) {
            peekTab = page
            peekFrom = tab.id
        }
    }

    enum PinWay: Equatable {
        case stays, tab, peek
    }

    /// A link and a window opened by the same click follow the same setting.
    /// A new window already has a destination of its own, even for about:blank.
    static func pinWay(_ url: URL, from page: URL?, newWindow: Bool, linksNewTab: Bool) -> PinWay {
        if newWindow {
            return !linksNewTab && peekable(url) ? .peek : .tab
        }
        if linksNewTab { return leavesPin(url, from: page) ? .tab : .stays }
        guard peekable(url),
              let there = url.host()?.lowercased(),
              let here = page?.host()?.lowercased()
        else { return .stays }
        return there != here && Vault.registrable(there) != Vault.registrable(here) ? .peek : .stays
    }

    /// Keep jumps within a page and sign-ins in the tab where they started.
    static func leavesPin(_ url: URL, from page: URL?) -> Bool {
        guard peekable(url), let host = url.host()?.lowercased() else { return false }
        if let page, var here = URLComponents(url: page, resolvingAgainstBaseURL: false),
           var there = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            here.fragment = nil
            there.fragment = nil
            if here.url == there.url { return false }
        }
        let signIn = ["login", "log-in", "log_in", "logon", "signin", "sign-in", "sign_in", "signon",
                      "logout", "log-out", "signout", "sign-out", "auth", "oauth", "oauth2", "sso", "saml", "authorize"]
        let first = host.split(separator: ".").first.map(String.init) ?? ""
        if signIn.contains(first) || ["accounts", "account", "id", "idp"].contains(first) { return false }
        let parts = url.path.lowercased().split(separator: "/").map(String.init)
        return !parts.contains { part in
            signIn.contains(part) || signIn.contains { part.hasPrefix($0 + ".") }
        }
    }

    /// What a pin may open in a peek: a web page, never about:blank, data:,
    /// blob: or anything else a page can name, which take the tab path.
    static func peekable(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host() != nil
    }

    /// A new window a pin's page asked for on a click, in the peek: built on
    /// the configuration WebKit hands over, whose view is given back to it,
    /// so the page loads into it and the one that asked keeps it as its
    /// opener. The click was checked before (see createWebViewWith).
    func peekWindow(_ configuration: WKWebViewConfiguration, from tab: Tab, going url: URL) -> Tab {
        makeRoomForPeek(over: tab)
        let page = Tab(shy: tab.shy, configuration: configuration)
        prepare(page)
        page.opener = tab.id
        page.setAddressOptimistically(url)
        if let host = url.host()?.lowercased() { tab.peeked = (Vault.registrable(host), Date()) }
        if #available(macOS 15.4, *) { Extensions.shared.openedAside(page) }
        withAnimation(Motion.settle) {
            peekTab = page
            peekFrom = tab.id
        }
        return page
    }

    /// A pin's page going after a link it just peeked at, by script: Google's
    /// results do, when the click didn't take the page away by itself. The
    /// peek already has it, and the pin stays.
    func followsPeek(_ url: URL, in tab: Tab) -> Bool {
        guard tab.pin != nil, let peeked = tab.peeked,
              Date().timeIntervalSince(peeked.at) < 3,
              let host = url.host()?.lowercased()
        else { return false }
        return Vault.registrable(host) == peeked.site
    }

    /// Put away: the page goes with the panel.
    func closePeek() {
        guard let page = peekTab else { return }
        withAnimation(Motion.quick) {
            peekTab = nil
            peekFrom = nil
        }
        letGo(page)
    }

    /// A tab's peek, up or waiting, goes with it: the tab closed, put away,
    /// put to sleep, or gone to another window or space.
    func closePeek(for tab: Tab) {
        if peekFrom == tab.id { closePeek() }
        if let waiting = waitingPeeks.removeValue(forKey: tab.id) { letGo(waiting.page) }
    }

    /// Every peek the window keeps, up and waiting: the window closing, or
    /// another space, whose tabs these aren't.
    func closeAllPeeks() {
        closePeek()
        let waiting = waitingPeeks.values.map(\.page)
        waitingPeeks = [:]
        waiting.forEach(letGo)
    }

    /// Peeks left waiting at least `wait`, let go as a tab asleep lets its
    /// page go (sleepIdle): a pin in the space on screen never sleeps, and
    /// its peek's page would otherwise have stayed open for good. Not one
    /// still busy, nor one holding something typed.
    func dropIdlePeeks(waiting wait: TimeInterval) {
        // One whose tab went some way other than closePeek(for:) has no tab
        // to come back with.
        for (id, waiting) in waitingPeeks where !(tabs + parkedTabs).contains(where: { $0.id == id }) {
            waitingPeeks[id] = nil
            letGo(waiting.page)
        }
        let now = Date()
        for (id, waiting) in waitingPeeks where now.timeIntervalSince(waiting.since) >= wait && busy(waiting.page) == nil {
            let page = waiting.page
            page.unsaved { [weak self, weak page] typed in
                // Asked a moment ago: put up and set aside again meanwhile,
                // it has waited no time at all.
                guard !typed, let self, let page, let still = self.waitingPeeks[id], still.page === page,
                      Date().timeIntervalSince(still.since) >= wait else { return }
                self.waitingPeeks[id] = nil
                self.letGo(page)
            }
        }
    }

    /// A peeked page let go for good: its questions and capture, and the
    /// page itself. Where it was shown is the caller's.
    private func letGo(_ page: Tab) {
        heldDialogs.removeValue(forKey: page.id)?.forEach { $0.dismiss() }
        settleCapture(for: page)
        if let web = page.built { cancelDisplay(for: web) }
        page.close()
    }

    /// Kept: a tab beside the one it was opened from, and in front. With
    /// Split View on, `beside` keeps it in a pair with that page instead —
    /// the page and what it linked to, side by side.
    func keepPeek(beside: Bool = false) {
        guard let page = peekTab else { return }
        // The tab it was opened from, which in a pair need not be the one
        // in front: kept, it goes beside that one, in its group.
        let from = peekFrom.flatMap { id in tabs.first { $0.id == id } } ?? active
        let place = placeForNew()
        // Kept from a grouped tab, it joins that group, as a link opened
        // from there does (see open).
        if prefs.usesTabGroups, !page.shy, let from { page.groupID = from.groupID }
        withAnimation(Motion.quick) {
            peekTab = nil
            peekFrom = nil
        }
        insert(page, at: place)
        if beside, prefs.splitView, let from, canJoin(page, beside: from) {
            pair(page, with: from, onLeft: false)
        } else {
            select(page)
        }
    }
}

/// The peek over the page: the page dimmed around it, and the panel.
struct PeekLayer: View {
    @ObservedObject var browser: Browser

    var body: some View {
        ZStack {
            // The dimming only fades. Grown and shrunk with the panel, its
            // edges travelled across the window as it came (Drice, 24 Sep 2026).
            if browser.peekInFront {
                Color.black.opacity(0.22)
                    .contentShape(Rectangle())
                    .onTapGesture { browser.closePeek() }
                    .transition(.opacity)
            }
            if browser.peekInFront, let tab = browser.peekTab {
                PeekPanel(browser: browser, tab: tab)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
    }
}

/// The panel itself, in the middle of the page.
struct PeekPanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab

    var body: some View {
        GeometryReader { geo in
            ZStack {
                HStack(alignment: .top, spacing: 10) {
                    // Solid underneath, as the page in the window is (see
                    // Stage): until the page draws its first frame, the
                    // panel was only its border over the page behind.
                    Page(tab: tab)
                        .background(Palette.ground)
                        .overlay {
                            if !tab.painted && tab.failure == nil {
                                PeekSkeleton().transition(.opacity.animation(Motion.quick))
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Palette.hairline, lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.25), radius: 30, y: 10)
                    VStack(spacing: 8) {
                        Knob("xmark", help: "Close (esc)") { browser.closePeek() }
                        // ⌥ on it keeps the page beside this one, with Split
                        // View on, as the button under it does.
                        Knob("arrow.up.left.and.arrow.down.right", help: "Open as a tab (⌘↩)") {
                            browser.keepPeek(beside: NSEvent.modifierFlags.contains(.option))
                        }
                        if browser.prefs.splitView {
                            Knob("rectangle.split.2x1", help: "Keep beside this page (⌥⌘↩)") { browser.keepPeek(beside: true) }
                        }
                    }
                }
                .frame(width: geo.size.width * 0.82, height: geo.size.height * 0.86)
                .offset(x: 21)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private struct Knob: View {
        let symbol: String
        let help: String
        let act: () -> Void
        @State private var hovering = false

        init(_ symbol: String, help: String, act: @escaping () -> Void) {
            self.symbol = symbol
            self.help = help
            self.act = act
        }

        var body: some View {
            Button(action: act) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 28, height: 28)
                    .background(hovering ? Palette.hover : Palette.ground, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(help)
            .onHover { hovering = $0 }
        }
    }
}

/// The peek's icon, worn by the pin it was opened from while it holds it:
/// on a square's corner, at the end of a row. The letter of its site until
/// the icon comes in.
struct PeekBadge: View {
    @ObservedObject var page: Tab
    var size: CGFloat = 16

    var body: some View {
        Mark(icon: page.icon, letter: page.monogram, size: size * 0.7)
            .frame(width: size, height: size)
            .background(Palette.ground, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: 1.5, y: 0.5)
            .allowsHitTesting(false)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}

/// A loose tab holding a peek, up or waiting on it: a small glyph of a
/// panel over a page before its title, in the row's ink, as its other
/// marks are (the flask, the private eye).
struct PeekMark: View {
    var colour: Color = Palette.muted

    var body: some View {
        Image(systemName: "rectangle.center.inset.filled")
            .font(.system(size: 9))
            .foregroundStyle(colour.opacity(0.7))
            .help("Has a peek open")
            .accessibilityLabel("Peek open")
            .transition(.opacity)
    }
}

/// What the peek shows until its page draws: the shape of a page — a bar
/// along the top, a heading, a picture, lines of text — in the faintest of
/// the window's own greys, with a light passing over it. Quick pages never
/// show it: it comes in only after a moment.
///
/// The light is moved by Core Animation: a perpetual SwiftUI animation lays
/// out the window every frame, even if the page never finishes loading.
/// Without motion, as the Mac's accessibility settings can ask, it is still.
struct PeekSkeleton: View {
    /// Unset in the app so the Mac's setting is read as the bones appear.
    var reducedMotion: Bool? = nil

    /// The light: a step above the shapes' grey toward the ground in light,
    /// and away from it in dark, so it reads as a sheen in both.
    static let light = NSColor(name: nil) { appearance in
        NSColor(white: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.225 : 0.975, alpha: 1)
    }

    @State private var shown = false

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width - 64, 760)
            ZStack {
                Palette.ground
                if shown {
                    ZStack {
                        Bones(width: width).foregroundStyle(Palette.wash).drawingGroup()
                        if !(reducedMotion ?? Motion.reduced) {
                            PeekSweep()
                                .mask(Bones(width: width))
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .transition(.opacity)
                }
            }
        }
        .allowsHitTesting(false)
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(Motion.timed(.easeOut(duration: 0.2))) { shown = true }
        }
    }

    /// The shapes, filled with whatever is in front: a page laid out at
    /// `width`, centred, from the top.
    private struct Bones: View {
        let width: CGFloat

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Circle().frame(width: 22, height: 22)
                    bar(96, 10)
                    Spacer(minLength: 0)
                    bar(44, 8); bar(52, 8); bar(36, 8)
                }
                .padding(.bottom, 44)
                bar(width * 0.72, 22).padding(.bottom, 12)
                bar(width * 0.46, 22).padding(.bottom, 18)
                HStack(spacing: 8) {
                    Circle().frame(width: 16, height: 16)
                    bar(120, 8)
                }
                .padding(.bottom, 26)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .frame(width: width, height: width * 0.36)
                    .padding(.bottom, 28)
                ForEach(Array([1, 0.97, 0.93, 0.98, 0.62].enumerated()), id: \.offset) { _, part in
                    bar(width * part, 9).padding(.bottom, 14)
                }
                Color.clear.frame(height: 14)
                ForEach(Array([0.95, 1, 0.84].enumerated()), id: \.offset) { _, part in
                    bar(width * part, 9).padding(.bottom, 14)
                }
            }
            .frame(width: width, alignment: .leading)
            .padding(.top, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }

        private func bar(_ length: CGFloat, _ height: CGFloat) -> some View {
            Capsule().frame(width: max(0, length), height: height)
        }
    }
}

/// A light passing over the bones, without waking SwiftUI for each frame.
struct PeekSweep: NSViewRepresentable {
    func makeNSView(context: Context) -> SweepView { SweepView() }
    func updateNSView(_ view: SweepView, context: Context) {}

    final class SweepView: NSView {
        private let gradient = CAGradientLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
            gradient.locations = [0, 0.5, 1]
            layer?.addSublayer(gradient)
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            effectiveAppearance.performAsCurrentDrawingAppearance {
                let light = PeekSkeleton.light
                gradient.colors = [light.withAlphaComponent(0).cgColor, light.cgColor, light.withAlphaComponent(0).cgColor]
            }
        }

        override func layout() {
            super.layout()
            let sizeChanged = gradient.bounds.size != CGSize(width: bounds.width * 0.6, height: bounds.height)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            gradient.frame = CGRect(x: bounds.width * 0.2, y: 0, width: bounds.width * 0.6, height: bounds.height)
            CATransaction.commit()
            if sizeChanged { animate() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            viewDidChangeEffectiveAppearance()
            animate()
        }

        private func animate() {
            gradient.removeAnimation(forKey: "sweep")
            guard window != nil, bounds.width > 0 else { return }
            let sweep = CABasicAnimation(keyPath: "position.x")
            sweep.fromValue = bounds.width * -0.3
            sweep.toValue = bounds.width * 1.3
            sweep.duration = 1.3
            sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            sweep.repeatCount = .infinity
            gradient.add(sweep, forKey: "sweep")
        }
    }
}
