import SwiftUI
import WebKit

// The column of tabs, folded away with ⌘S.
//
// The column is two hundred and some points the page never gets back, even
// while all you do is read. Folded, the page takes the whole window. The tabs
// are one push against its edge away: the column slides out over the
// page, the same column with the same rows, and goes again once the pointer
// leaves it. A short grace before it goes, so a hand that overshoots on the
// way back in doesn't lose it.
//
// The traffic lights go with it. They live in the column's corner, and left
// alone over a page they sit on top of whatever the page put in its own
// corner — a logo, a menu button. They come back with the column when it
// slides out, which is also where the window is dragged from.
//
// Folding lasts the session. A browser opening with no tabs anywhere on
// screen, for a reason set days ago, reads as a broken one.
//
// Unless that is the reason: Settings can keep the column folded for good,
// Arc's way, and then the fold is where it rests, at launch and after every
// change of layout. ⌘S still brings it out to stay, and puts it away again.
// Folded like that, the edge is met far more often by a hand on its way
// somewhere else — the Dock, the window beside — than by one reaching for
// the tabs, so the column waits for the pointer to settle there a moment
// before it comes. Folded by hand with ⌘S, it comes at once, as it always did.
//
// The edge isn't only where the pointer stops. A hand flung at it, with the
// window away from the screen's own edge, sails past it off the window, and
// was never seen at the edge at all. Just past the edge counts as the edge,
// if the pointer got there from the window, not from beyond, and once it
// rests there a moment: a pointer only crossing to a display on that side
// goes on through. And while the column is out, a pointer just past the
// edge is still on it.
//
// While a tab's address is being typed into its row, the column stays out:
// the pointer drifting off it is no reason to take the field away.

extension Browser {
    /// ⌘S. The column out of the way, or back.
    func toggleFold() {
        // Out over the page already (the pointer at the edge brought it):
        // it stays where it is, beside the page now. Put away first and then
        // brought out, it went for a frame, the page bare where the column
        // had been with the window's buttons over it, and slid out again.
        if folded, peeking {
            leaveOnGlass(false)
            withAnimation(Motion.folding(out: true)) {
                peeking = false
                folded = false
            }
            return
        }
        // Only if it was out: set at all, every row of the column is built
        // again, 30 of them with 30 tabs, before the slide starts.
        if peeking { peeking = false }
        // Going away, what a page grows into is in its own colour until
        // WebKit has drawn it there (see cover).
        if !folded { Browser.cover(shownPages) }
        setFolded(!folded)
    }

    func setFolded(_ away: Bool) {
        let carry = away && !folded && glassy && !Motion.reduced
        if carry || leavingOnGlass { leaveOnGlass(carry) }
        withAnimation(Motion.folding(out: !away)) { folded = away }
        if carry { leaveOnGlass(false, after: Motion.columnAway + 0.1) }
    }

    /// The pages on screen beside the column: the one in front, and the
    /// rest of its pair in Split View.
    private var shownPages: [WKWebView] {
        guard let active else { return [] }
        let shown = activeSplit.map { pair in pair.tabs.compactMap { id in tabs.first { $0.id == id } } } ?? [active]
        return shown.compactMap { $0.isWeb && !$0.asleep && !$0.floating ? $0.built : nil }
    }

    /// What each of `pages` grows into, once its size changes, covered in
    /// the page's own colour until WebKit has drawn it at that size.
    ///
    /// WebKit draws a page that has grown at its old size until its web
    /// process has laid it out again, and the rest of the view shows the web
    /// view's own ground: black or white with the look, the column's width
    /// across. A page busy on a resize, a large web app or one that works
    /// when the window changes size, had that block slide into the window on
    /// the far side and stay until it was ready. The cover lies over only
    /// what the page hasn't drawn, in the colour WebKit gives the page's
    /// surround, and goes once the page has been put on screen at its new
    /// size, or after a second whatever happens.
    static func cover(_ pages: [WKWebView]) {
        guard !pages.isEmpty else { return }
        let sizes = pages.map(\.frame.size)
        let until = CFAbsoluteTimeGetCurrent() + 0.25
        func resized() {
            let grown = zip(pages, sizes).filter { page, size in
                page.frame.width > size.width + 0.5 || page.frame.height > size.height + 0.5
            }
            guard !grown.isEmpty else {
                // Not resized yet: asked again each turn, for a moment.
                guard CFAbsoluteTimeGetCurrent() < until,
                      zip(pages, sizes).allSatisfy({ $0.frame.size == $1 }) else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { resized() } }
                return
            }
            var covers: [NSView] = []
            for (page, old) in grown {
                for rect in undrawn(page, old: old) {
                    let cover = FoldCover(frame: rect)
                    cover.wantsLayer = true
                    cover.layer?.backgroundColor = page.underPageBackgroundColor.cgColor
                    page.addSubview(cover)
                    covers.append(cover)
                }
            }
            var gone = false
            let remove = {
                guard !gone else { return }
                gone = true
                covers.forEach { $0.removeFromSuperview() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { remove() } }
            presented(grown.map(\.0), remove)
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { resized() } }
    }

    /// The part of `page`, now larger than `old`, that WebKit has yet to
    /// draw: past the old width, and below the old height. Its drawing
    /// keeps to the top left corner.
    static func undrawn(_ page: NSView, old: CGSize) -> [CGRect] {
        let size = page.bounds.size
        var rects: [CGRect] = []
        if size.width > old.width {
            rects.append(CGRect(x: old.width, y: 0, width: size.width - old.width, height: size.height))
        }
        if size.height > old.height {
            let tall = size.height - old.height
            rects.append(CGRect(x: 0, y: page.isFlipped ? old.height : 0, width: min(old.width, size.width), height: tall))
        }
        return rects
    }

    /// `finish` once WebKit has put each of `pages` on screen again, its
    /// next presentation asked of its private side. A WebKit without that
    /// question never calls it, and the caller's own time limit stands.
    private static func presented(_ pages: [WKWebView], _ finish: @escaping @MainActor () -> Void) {
        var left = pages.count
        let ask = NSSelectorFromString("_doAfterNextPresentationUpdate:")
        for page in pages {
            guard page.responds(to: ask), let imp = page.method(for: ask) else { continue }
            typealias Then = @convention(block) () -> Void
            typealias After = @convention(c) (AnyObject, Selector, Then) -> Void
            let then: Then = {
                MainActor.assumeIsolated {
                    left -= 1
                    if left == 0 { finish() }
                }
            }
            unsafeBitCast(imp, to: After.self)(page, ask, then)
        }
    }

    /// The folded column out over the page, or back in.
    func peek(_ out: Bool) {
        if out, leavingOnGlass { leaveOnGlass(false) }
        withAnimation(Motion.folding(out: out)) { peeking = out }
    }

    /// A page filling the screen in front of this window. With
    /// Preferences.keepsWindow, one settled in a Space of its own isn't, once
    /// this window's Space is the one in view: the window is whole again, to
    /// be used beside the video.
    func fillsHere(_ tab: Tab) -> Bool {
        guard tab.immersed else { return false }
        guard prefs.keepsWindow, let window, tab.built?.fullscreenState == .inFullscreen else { return true }
        return !window.isOnActiveSpace
    }

    /// The tab in front is such a page.
    var frontFillsHere: Bool { active.map(fillsHere) ?? false }

    /// Whether something of the window's lies over `page` at `point`, in the
    /// window's own coordinates: a peek over the page in front (not over its
    /// own), the address field or a panel over it, the Find bar, or the
    /// folded column out over the page. The page then
    /// hears nothing of the pointer there (see PageView.underCover). The
    /// column's edge while it is away, and the column sliding back in,
    /// cover the page from the pointer's moves but not from a `press`.
    func covers(_ page: NSView, at point: NSPoint, press: Bool = false) -> Bool {
        guard let window, page.window === window else { return false }
        if peekInFront, let peek = peekTab, peek.built !== page { return true }
        // The address field raised over the page in front, by ⌘L or by ⌘T's
        // floating field, dims all of that page and only that page: with
        // Split View on, the other pane is still there to point at.
        if editing, let active, !active.isBlank, active.built === page { return true }
        // What comes over the whole window: the ⌃Tab switcher, the hidden
        // elements' list (a click beside it puts it away), Welcome and
        // What's New.
        if tabSwitcher.visible || reviewing || styling != nil || welcoming || newsShowing { return true }
        // The Find bar is a pill over one corner of the page: whatever a
        // click there would land on decides. Asking the window costs far more
        // than the flags above, so only while the bar is open.
        if finding, let frame = window.contentView?.superview,
           let hit = frame.hitTest(frame.convert(point, from: nil)),
           hit !== page, !hit.isDescendant(of: page) {
            return true
        }
        guard folded, !frontFillsHere, let size = window.contentView?.bounds.size else { return false }
        let right = prefs.sidePosition == .right
        // Out, or still sliding back in: where it lies.
        let lies = right ? point.x >= size.width - prefs.columnWidth : point.x <= prefs.columnWidth
        if peeking { return lies }
        guard !press else { return false }
        if ProcessInfo.processInfo.systemUptime < columnGoneAt { return lies }
        // Away: the edge that brings it out. The pointer waits there for
        // the column, and a page's own menu along that edge (a mail site's
        // rail opens on hover) is not to stir for a column on its way. Not
        // in full screen's corner, which doesn't bring it (see follow).
        if window.styleMask.contains(.fullScreen), size.height - point.y < Fold.fullScreenCorner { return false }
        return right ? point.x >= size.width - Fold.edge : point.x < Fold.edge
    }
}

/// Over the window: the column, beside the page or folded away; out over
/// the page once the pointer is at the window's chosen side.
struct Fold: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    /// The column's width while its edge is held, for the page beside it
    /// (see HeldEdges).
    var onDrag: (CGFloat?) -> Void = { _ in }

    /// The column going back in, a moment after the pointer left it.
    @State private var leaving: DispatchWorkItem?
    /// The column coming out, once the pointer has settled on the edge.
    @State private var arriving: DispatchWorkItem?
    /// The pointer is over the column.
    @State private var inside = false
    @State private var pointer = Pointer()

    /// How near the edge the pointer has to be.
    static let edge: CGFloat = 6
    /// How far past the window's edge, on the column's side, the pointer
    /// still counts as on it.
    private static let overshoot: CGFloat = 48
    /// The grace before the column goes back in. With the time the slide
    /// takes to start, the column begins to go as soon after the pointer
    /// leaves as Dia's does. Arc doesn't wait at all, which loses the column
    /// to a hand that overshoots on the way back in.
    private static let grace: TimeInterval = 0.065
    /// How far down from the top, in full screen, the edge leaves the
    /// window's buttons alone: the menu bar and the title bar macOS brings
    /// down with it.
    static let fullScreenCorner: CGFloat = 60
    /// The band along the top that is the title bar over the page. At 8
    /// it was hard to find with the pointer; 12 is still under a page's
    /// own first line of anything to click, and what a page does have to
    /// press there is left to it (see DragStrip.overPage).
    private static let top: CGFloat = 12
    /// How long the pointer rests on the edge before a column folded for
    /// good comes out. Long enough to cross the edge, short enough not to be
    /// waited for.
    private static let dwell: TimeInterval = 0.15

    var body: some View {
        ZStack(alignment: onRight ? .topTrailing : .topLeading) {
            // The page reaches the window's top edge — beside the column, and
            // everywhere once it is folded away — and there was nowhere there
            // to drag the window from, or to double-click to fill the screen:
            // only the column's own corner, gone when folded. A band too thin
            // to be in a page's way stands in for the title bar along the
            // whole top; the column lies over it with its own.
            if !browser.frontFillsHere {
                // Over the page, which keeps what it has to press there.
                DragStrip(overPage: true)
                    // Edge to edge, stop before the first toolbar button.
                    .frame(height: browser.paneToolbarsShown && !browser.asCards ? PaneToolbar.topInset : Fold.top)
                    .frame(maxWidth: .infinity)
            }
            ZStack(alignment: onRight ? .trailing : .leading) {
                Color.clear.frame(width: 0)
                // The one column, beside the page or folded away: ⌘S
                // slides it rather than trading it for another. Two
                // columns, one beside the page and one here for the fold,
                // had every row built four times over on each ⌘S, 130 to
                // 165ms of the main thread with 30 tabs before the slide's
                // first frame, against a slide of 150ms (measured
                // 2026-11-06, bench foldtime).
                //
                // Kept while folded, off the window's edge, and slid out
                // and back rather than made anew each time. Made anew,
                // every row was built again on every peek, about 60ms of
                // the main thread before the first frame, so the column
                // came out late; and a pointer turning back met a new
                // column rather than the one on its way in. It stays in
                // accessibility while away: taken out of it as it went
                // and put back as it came, its rows had the window's
                // whole accessibility tree rebuilt each time, up to
                // 120ms of the main thread with the slide waiting.
                //
                // Its shadow falls from a ground laid under it. Cast by the
                // column itself, it was drawn again from every row, icon and
                // title on each frame of the slide, the column's full height
                // over: in full screen, the whole screen's, and the slide
                // lagged there. Cast it only from the opaque ground the
                // column wears when it peeks over the page. A solid
                // layer behind the resting column would hide the glass.
                // Away exactly when the lights are, which ride with it.
                SideBar(browser: browser, prefs: prefs, onFrame: browser.asCards, onDrag: onDrag)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
                        browser.columnFrame = frame
                    }
                    .modifier(FoldShadow(ground: browser.columnGround, x: onRight ? -4 : 4,
                                         strength: browser.folded && browser.peeking ? 1 : 0))
                    .offset(x: lightsOff ? (onRight ? prefs.columnWidth : -prefs.columnWidth) : 0)
                    .allowsHitTesting(!lightsOff)
                    .transition(.move(edge: onRight ? .trailing : .leading))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: onRight ? .trailing : .leading)
            // As the page beside it moves (see ContentView).
            .animation(Motion.glide, value: prefs.sidePosition)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: onRight ? .topTrailing : .topLeading)
        .ignoresSafeArea()
        .onAppear {
            hideLights()
            watch()
        }
        .onDisappear {
            resetPending()
            pointer.stop()
        }
        // A column folded for good is folded before there is a window to
        // hide the lights of; they go once there is one.
        .background(WindowSetup { window in
            window.standardWindowButton(.closeButton)?.superview?.isHidden = lightsOff && !window.styleMask.contains(.fullScreen)
            pointer.window = window
            watch()
        })
        .onChange(of: lightsOff) { _, _ in hideLights() }
        // Into full screen, the buttons are given back to macOS; out of it,
        // they go the way the fold says again.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { note in
            if (note.object as? NSWindow) === browser.window { hideLights() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
            if (note.object as? NSWindow) === browser.window { hideLights() }
        }
        .onChange(of: folding) { _, _ in
            resetPending()
            watch()
        }
        .onChange(of: prefs.sidePosition) { _, _ in
            resetPending()
            browser.peeking = false
            // This window's own bar: every window hears the change, and each
            // had set the front window's by its own fold, the last one
            // deciding. In full screen the buttons are macOS's to show (see
            // hideLights); hidden here, they were missing from the bar that
            // comes down with the menu bar until the column next came out.
            if let window = browser.window, let bar = window.standardWindowButton(.closeButton)?.superview {
                Fold.reset(bar, hidden: lightsOff && !window.styleMask.contains(.fullScreen))
            }
        }
        .onChange(of: prefs.columnWidth) { _, _ in
            if browser.folded { hideLights() }
        }
        .onChange(of: prefs.sideHides) { _, hides in
            resetPending()
            browser.peeking = false
            browser.setFolded(hides)
        }
        // New Group can be asked for with the column folded. Keep the
        // name in sight even if the pointer left while its menu was up.
        .onChange(of: browser.namingInColumn, initial: true) { _, naming in
            if naming, folding { peek(true) }
            if !naming, !inside, browser.peeking { peek(false) }
        }
        // The same for the field raised from the column's address bar, and
        // for the site's controls hanging from it.
        .onChange(of: browser.barField) { _, anchor in
            if anchor == nil, !inside, !holding, browser.peeking { peek(false) }
        }
        .onChange(of: browser.siteControlsShown) { _, shown in
            if !shown, !inside, !holding, browser.peeking { peek(false) }
        }
    }

    /// Something opened from the column, still open: the site's controls
    /// or the field raised from the address bar. Folding the column would take it along, so it holds
    /// the column out wherever the pointer has gone, over the page included
    /// (#88).
    private var holding: Bool {
        browser.barField != nil || browser.siteControlsShown
    }

    /// Folded, and not taken over by a page filling the screen.
    private var folding: Bool {
        browser.folded && !browser.frontFillsHere
    }

    private var lightsOff: Bool {
        browser.folded && !browser.peeking
    }

    private var onRight: Bool {
        prefs.sidePosition == .right
    }

    private func resetPending() {
        arriving?.cancel()
        arriving = nil
        leaving?.cancel()
        leaving = nil
        inside = false
    }

    /// The pointer is watched only while there is something folded for it
    /// to bring out; the rest of the time no move of it costs anything.
    private func watch() {
        if folding {
            pointer.start { follow() }
        } else {
            pointer.stop()
        }
    }

    /// Opens or closes the column from the pointer's actual position, on
    /// every move. Hover events weren't enough: a view that appears under a
    /// still pointer never gets "entered", so it never gets "exited" either,
    /// and after a few quick opens and closes the column stayed open, or the
    /// edge stopped opening it.
    private func follow() {
        guard folding, let window = pointer.window, window.isVisible else { return pass() }
        let screen = NSEvent.mouseLocation
        let point = window.convertPoint(fromScreen: screen)
        let size = window.frame.size
        let inWindow = point.x >= 0 && point.x < size.width && point.y >= 0 && point.y < size.height
        // Distance from the column's edge.
        let distance = onRight ? size.width - point.x : point.x
        // Just past the column's edge, beside the window rather than above
        // or below it, come off the window to get there, and not on the Dock
        // or the menu bar.
        let past = onRight ? point.x - size.width : -point.x
        let beside = past > 0 && past < Fold.overshoot
            && point.y >= 0 && point.y < size.height
        let overshot = beside && pointer.crossing
            && NSScreen.screens.contains { $0.visibleFrame.contains(screen) }
        pointer.crossing = inWindow || overshot
        if browser.peeking {
            pass()
            // Only this window counts, not another app's window over it. One
            // of this app's own windows, such as a popover opened from the
            // column, counts as the column.
            let top = NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0)
            let onWindow = top == window.windowNumber
            let onOwnPanel = !onWindow && NSApp.windows.contains { $0.windowNumber == top }
            let reach = prefs.columnWidth
            // An extension's popup hangs from its button in the column: the
            // column stays out while it is up, or the popup is left hanging
            // from nothing (see ExtensionPopup).
            let popup = if #available(macOS 15.4, *) { ExtensionPopup.shared.isUp } else { false }
            let over = onOwnPanel || popup || holding || overshot || (onWindow && inWindow && distance < reach)
            if over != inside { inside = over }
            peek(over)
        } else if inWindow, distance < Fold.edge,
                  // In full screen, not from the corner where macOS brings
                  // the window's buttons down with the menu bar: the column
                  // came out over them there, on the way to the red one (#241).
                  !(window.styleMask.contains(.fullScreen) && size.height - point.y < Fold.fullScreenCorner) {
            // Which window is under the pointer is asked only here, at the
            // edge: another app's window over it doesn't bring the column out.
            guard NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0) == window.windowNumber
            else { return pass() }
            if arriving == nil { arrive() }
        } else if overshot {
            // Off the window, so whatever is under the pointer isn't it. The
            // wait starts again with every move: the column comes once the
            // pointer stops, not while it is on its way somewhere else.
            arrive(resting: true)
        } else {
            pass()
        }
    }

    /// The pointer on the edge: out at once, or after the dwell when the
    /// column is folded for good, and for the pointer just past the edge.
    private func arrive(resting: Bool = false) {
        guard resting || prefs.sideHides else { return peek(true) }
        pass()
        let coming = DispatchWorkItem {
            arriving = nil
            peek(true)
        }
        arriving = coming
        DispatchQueue.main.asyncAfter(deadline: .now() + Fold.dwell, execute: coming)
    }

    /// The pointer crossed the edge without stopping.
    private func pass() {
        guard let arriving else { return }
        arriving.cancel()
        self.arriving = nil
    }

    /// Out at once; in only once the pointer has stayed away for the grace,
    /// counted from when it left rather than from its latest move.
    private func peek(_ out: Bool) {
        if out {
            if let leaving {
                leaving.cancel()
                self.leaving = nil
            }
            guard !browser.peeking else { return }
            browser.peek(true)
        } else {
            guard leaving == nil else { return }
            let going = DispatchWorkItem {
                leaving = nil
                guard !browser.namingInColumn, !holding else { return }
                browser.peek(false)
            }
            leaving = going
            DispatchQueue.main.asyncAfter(deadline: .now() + Fold.grace, execute: going)
        }
    }

    /// The title bar's own view holds the three buttons and the resting
    /// circles drawn over them while the app is behind (see RestingLights),
    /// so hiding it hides both, and hidden buttons take no clicks.
    private func hideLights() {
        guard let bar = browser.window?.standardWindowButton(.closeButton)?.superview else { return }
        // In full screen the buttons are macOS's to show, in the bar that
        // comes down with the menu bar; hidden or slid away here, they were
        // missing from it, or out of reach behind the column (#241).
        if browser.window?.styleMask.contains(.fullScreen) == true {
            bar.layer?.removeAnimation(forKey: "fold")
            bar.isHidden = false
            return
        }
        Fold.slide(bar, off: lightsOff, by: prefs.columnWidth, right: onRight)
    }

    /// The window in front's title bar, for the bench.
    static var titlebar: NSView? {
        Links.window?.standardWindowButton(.closeButton)?.superview
    }

    /// Bumped by every slide, so one that was overtaken doesn't hide the
    /// lights on its way out.
    private static var slides = 0

    /// Drop an overtaken slide when the column changes sides.
    static func reset(_ bar: NSView, hidden: Bool) {
        slides += 1
        bar.layer?.removeAnimation(forKey: "fold")
        bar.isHidden = hidden
    }

    /// The lights ride with the column, as everything else in its corner
    /// does. Shown or hidden at once, they stood in their place while the
    /// column was still sliding in under them, and vanished before it had
    /// gone. So they come in from the chosen edge and go back off it, on the
    /// column's own spring (Motion.fold, in Core Animation's terms) — from
    /// wherever they are, when the pointer turns back halfway.
    static func slide(_ bar: NSView, off: Bool, by width: CGFloat, right: Bool = false) {
        slides += 1
        let turn = slides
        guard let layer = bar.layer else {
            bar.isHidden = off
            return
        }
        // With Reduce Motion on, the column comes and goes at once, and the
        // lights with it.
        if Motion.reduced {
            layer.removeAnimation(forKey: "fold")
            bar.isHidden = off
            return
        }
        let path = "transform.translation.x"
        let gone: CGFloat = right ? width : -width
        let still = layer.animation(forKey: "fold") != nil
        let from = still
            ? (layer.presentation()?.value(forKeyPath: path) as? CGFloat ?? 0)
            : (bar.isHidden ? gone : 0)
        let to: CGFloat = off ? gone : 0
        guard from != to else {
            layer.removeAnimation(forKey: "fold")
            bar.isHidden = off
            return
        }
        let fold = Motion.fold(out: !off)
        let spring = CASpringAnimation(keyPath: path)
        spring.mass = 1
        spring.stiffness = pow(2 * .pi / fold.response, 2)
        spring.damping = 4 * .pi * fold.damping / fold.response
        spring.fromValue = from
        spring.toValue = to
        spring.duration = spring.settlingDuration
        spring.fillMode = .forwards
        spring.isRemovedOnCompletion = false
        bar.isHidden = false
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            MainActor.assumeIsolated {
                guard turn == slides else { return }
                layer.removeAnimation(forKey: "fold")
                bar.isHidden = off
            }
        }
        layer.add(spring, forKey: "fold")
        CATransaction.commit()
    }
}

/// The shadow the column casts over the page while it is out. It draws
/// past its edge, where a slide by its own width doesn't take it: sliding
/// away, the column was gone and its shadow still lay along the window's
/// edge, until it vanished at once (#441). So it goes with the slide, from
/// full to nothing, and is gone when the column is. The slide itself stays
/// the column's width: the window's buttons ride in its corner by exactly
/// that much.
private struct FoldShadow: ViewModifier {
    let ground: Bool
    var x: CGFloat = 0
    var strength: Double = 1

    /// Cast from a ground laid behind: a shadow from the column itself fell
    /// from every row, icon and title. Combined with the slide, this comes
    /// first and the offset second: the offset moves only what it wraps,
    /// and a ground laid outside it stayed where the column had been, a
    /// blank band over the page until the slide was over.
    func body(content: Content) -> some View {
        content.background {
            if ground { Palette.ground.shadow(color: Color.black.opacity(0.14 * strength), radius: 20, x: x) }
        }
    }
}

/// The pointer's moves, wherever it goes, while something is folded: over
/// this app's windows, and over everything else while another app is in
/// front, since the edge is still the edge with Eden behind.
@MainActor
private final class Pointer {
    weak var window: NSWindow?
    /// The pointer is over the window, or just went off the column's edge from
    /// it and hasn't gone further.
    var crossing = false
    private var local: Any?
    private var global: Any?
    /// The window's own say on mouse-moved events, given back when the
    /// watch ends.
    private var accepted = false

    func start(_ moved: @escaping @MainActor () -> Void) {
        guard local == nil, let window else { return }
        crossing = false
        // The pointer's moves reach the monitor wherever it is over the
        // window, not only over what tracks it — for as long as the watch
        // lasts, and no longer.
        accepted = window.acceptsMouseMovedEvents
        window.acceptsMouseMovedEvents = true
        local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { event in
            MainActor.assumeIsolated { moved() }
            return event
        }
        global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { _ in
            MainActor.assumeIsolated { moved() }
        }
    }

    func stop() {
        guard local != nil || global != nil else { return }
        if let local { NSEvent.removeMonitor(local) }
        if let global { NSEvent.removeMonitor(global) }
        local = nil
        global = nil
        window?.acceptsMouseMovedEvents = accepted
    }
}

/// What a page has yet to draw while it grows (see Browser.cover): its
/// own colour, never in the way of the pointer.
final class FoldCover: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isOpaque: Bool { true }
}
