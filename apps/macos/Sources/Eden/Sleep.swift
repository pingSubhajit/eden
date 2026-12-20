import EdenCore
import AppKit
import WebKit

// Tabs you aren't using, put to sleep.
//
// A page open in a tab keeps its whole content process — a hundred to three
// hundred megabytes, running its timers, holding its sockets — for as long as
// the tab exists. Twenty tabs is two or three gigabytes spent on the nineteen
// nobody is looking at. So a tab left alone for half an hour gives its page
// back, and keeps what it takes to come back exactly where it was: its
// history, its scroll position, and a picture to show while the page is
// rebuilt underneath (see Tab.sleep).
//
// Some tabs never sleep, because waking them couldn't give back what they
// were doing: the one on screen, pinned tabs (those are put down by hand,
// with ⌘W), a tab playing sound, on a call, sending a download, holding its
// video out in the little window, or holding something typed and not sent.
// A pin stays awake only in the space on screen: in a space you aren't in it
// sleeps after the same wait as the tabs beside it, unless its site may send
// notifications, which a page asleep couldn't (#569). Five spaces of five
// pins was twenty-five pages that never let go.
//
// With the last window closed and the app still running, there is nothing
// on screen to wait for: the tabs the same rules let go sleep at once (see
// sleepShut), and the ones on screen wake when the window comes back.
//
// Half an hour is Normal. Settings › Tabs › How soon tabs sleep makes it
// two hours (Later) or ten minutes (Sooner).
//
// In Low Power Mode, with Settings › General › Save power in Low Power Mode
// turned on, the wait is never longer than Sooner's ten minutes: a page asleep
// runs no timers and wakes no processor. A Mac that is only hot keeps the pace
// chosen. The look reads the wait each time, so it follows the switch at once.
//
// When macOS says memory is short, the wait shrinks, whatever was chosen: to
// five minutes on a warning, to nothing when it is critical.

/// How soon tabs sleep, as chosen in Settings. Three levels rather than
/// numbers: what someone decides is how much a waking tab bothers them, not
/// how many minutes.
enum SleepPace: String, CaseIterable, Identifiable {
    case later, normal, sooner

    nonisolated static let key = "tabs.sleep.pace"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .later: return "Later"
        case .normal: return "Normal"
        case .sooner: return "Sooner"
        }
    }

    /// Away this long, a tab sleeps.
    var wait: TimeInterval {
        switch self {
        case .later: return 2 * 60 * 60
        case .normal: return 30 * 60
        case .sooner: return 10 * 60
        }
    }

    /// What the line in Settings says under the choice.
    var detail: String {
        switch self {
        case .later: return "After two hours away."
        case .normal: return "After half an hour away."
        case .sooner: return "After ten minutes away."
        }
    }

    /// The one chosen, Normal until someone chooses.
    nonisolated static var chosen: SleepPace {
        Store.settings.string(forKey: key).flatMap(SleepPace.init) ?? .sooner
    }
}

extension Browser {
    /// How long a tab has to go without being looked at: the chosen pace's
    /// wait, no longer than Sooner's in Low Power Mode when the switch for it
    /// is on, or `sleep.after` in seconds, for the bench and the measurements.
    static var sleepAfter: TimeInterval {
        let set = Store.settings.double(forKey: "sleep.after")
        if set > 0 { return set }
        let wait = SleepPace.chosen.wait
        return Motion.savingPower ? min(wait, SleepPace.sooner.wait) : wait
    }

    /// Started once, at launch. The same look closes the tabs left alone
    /// longest, when tabs close themselves (see Closing.swift).
    func watchForSleep() {
        let every = min(60, max(5, Browser.sleepAfter / 4))
        let timer = Timer(timeInterval: every, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sleepIdle()
                self?.closeLeftAlone()
            }
        }
        timer.tolerance = every / 4
        RunLoop.main.add(timer, forMode: .common)
        dozing = timer

        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let event = self.pressure?.data else { return }
                self.sleepIdle(within: event.contains(.critical) ? 0 : 5 * 60)
            }
        }
        source.resume()
        pressure = source
    }

    /// Every tab that has gone long enough without being looked at, the one
    /// left longest first.
    func sleepIdle(within given: TimeInterval? = nil) {
        guard prefs.sleepsTabs else { return }
        let wait = given ?? Browser.sleepAfter
        dropIdlePeeks(waiting: wait)
        let now = Date()
        // The rows of the other spaces too: parked is not the same as used.
        let idle = (tabs + parkedTabs)
            .filter { now.timeIntervalSince($0.touched) >= wait && awake(because: $0) == nil }
            .sorted { $0.touched < $1.touched }
        // One after another, not all at once: each is pictured at the screen's
        // pixels first, and under memory pressure every idle tab pictured
        // together asked for most memory in the very moment there was least.
        // A page that never answers holds up the rest for a moment at most.
        var rest = idle[...]
        func next() {
            guard let tab = rest.popFirst() else { return }
            // Looked at since the list was made, while the ones before it
            // slept: not idle any more.
            guard Date().timeIntervalSince(tab.touched) >= wait else { return next() }
            var moved = false
            let onward = {
                guard !moved else { return }
                moved = true
                next()
            }
            sleep(tab) { _ in onward() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { onward() }
        }
        next()
    }

    /// The last window closed with the app running (Browsers.closing):
    /// the sound its tabs play stops, as closing a window stops it, and
    /// those tabs can then sleep with the others. A video floated out of the
    /// window or in picture in picture is still on screen and plays on; a
    /// call or a screen recording goes on too. The tabs it paused.
    @discardableResult
    func hushShut() -> [Tab] {
        guard shut else { return [] }
        let hushed = (tabs + parkedTabs).filter(hushesOnShut)
        // An empty handler, not nil: see Tab.discard.
        for tab in hushed { tab.built?.pauseAllMediaPlayback {} }
        return hushed
    }

    /// Whether closing the last window stops this tab's sound (hushShut).
    func hushesOnShut(_ tab: Tab) -> Bool {
        guard tab.noisy else { return false }
        if tab.floating || floating == tab.id || pictured == tab.id { return false }
        if let web = tab.built {
            if web.cameraCaptureState != .none || web.microphoneCaptureState != .none { return false }
            if #available(macOS 15.4, *), ExtensionCapture.screen(web) { return false }
        }
        return true
    }

    /// The last window closed with the app running (Browsers.closing):
    /// nothing is on screen any more, so every tab the rules here let go
    /// sleeps now rather than half an hour on, as Safari and Chrome close
    /// theirs. The tabs stay, with their history, place and picture, for
    /// the window that comes back (see `shut`). One playing sound, on a
    /// call, downloading, with its video out or holding something typed
    /// stays awake, as it would at any other time. A page still loading is
    /// looked at once more a little later.
    func sleepShut(again: Bool = true) {
        guard prefs.sleepsTabs, shut else { return }
        let all = tabs + parkedTabs
        let loading = all.contains { awake(because: $0) == "still loading" }
        // One after another, as sleepIdle goes, not all at once: each is
        // pictured at the screen's pixels first, and every tab of a full
        // window pictured in the same moment asked for most memory at once.
        // A call while they're going (the one for pages still loading, or
        // after the sound stops) adds what isn't queued yet, and the window
        // back stops the rest.
        let going = shutting != nil
        let queued = shutting ?? []
        shutting = queued + all.filter { tab in !tab.asleep && !queued.contains { $0 === tab } }
        if !going { sleepNextShut() }
        guard again, loading else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.sleepShut(again: false) }
    }

    /// The first of `shutting`, then the next once it has gone to sleep or
    /// has had a few seconds to: a page that never answers holds up the rest
    /// for a moment at most. The one going stays first in the queue until
    /// then, so a call meanwhile doesn't queue it again behind the others.
    private func sleepNextShut() {
        guard shut, let tab = shutting?.first else {
            shutting = nil
            return
        }
        var moved = false
        let onward = { [weak self] in
            guard !moved, let self else { return }
            moved = true
            if self.shutting?.first === tab { self.shutting?.removeFirst() }
            self.sleepNextShut()
        }
        sleep(tab) { _ in onward() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { onward() }
    }

    /// The window back after `sleepShut`: the tabs it shows wake, the others
    /// wait to be looked at, as after a launch.
    func wakeShown() {
        for tab in tabs where visibleTabIDs.contains(tab.id) { _ = tab.wake() }
    }

    /// Why a tab has to stay awake — nil when nothing keeps it. The clock is
    /// the caller's business; this is everything else.
    func awake(because tab: Tab) -> String? {
        // With the last window closed (`shut`) nothing is on screen.
        if !shut, visibleTabIDs.contains(tab.id) { return "on screen" }
        if tab.pin != nil, let kept = pinKept(tab) { return kept }
        if tab.bench { return "a bench tab" }
        if tab.isBlank { return "blank" }
        if tab.asleep { return "already asleep" }
        guard tab.built != nil else { return "no page" }
        if tab.loading { return "still loading" }
        return busy(tab)
    }

    func keepsAwake(_ tab: Tab) -> Bool {
        guard prefs.keepsSitesAwake, let host = tab.awakeHost else { return false }
        return (tab.shy ? tab.awakeSites : prefs.awakeSites).contains(host)
    }

    func keepAwake(_ on: Bool, for tab: Tab) {
        guard let host = tab.awakeHost else { return }
        if tab.shy {
            if on { tab.awakeSites.insert(host) } else { tab.awakeSites.remove(host) }
        } else {
            if on { prefs.awakeSites.insert(host) } else { prefs.awakeSites.remove(host) }
        }
    }

    /// Why a pin stays awake: always in the space on screen; in one you
    /// aren't in, or with the last window closed, only while its site may
    /// send notifications.
    private func pinKept(_ tab: Tab) -> String? {
        guard shut || parked.values.contains(where: { $0.tabs.contains { $0 === tab } }) else { return "pinned" }
        return mayNotify(tab) ? "pinned, and its site may send notifications" : nil
    }

    /// Whether the site on the tab is allowed to send notifications (see
    /// Notifications.swift): answered yes, with notifications on in Settings.
    func mayNotify(_ tab: Tab) -> Bool {
        guard prefs.siteNotifications, !tab.shy, let url = tab.address,
              let scheme = url.scheme, let host = url.host(), !host.isEmpty else { return false }
        let site = Browser.origin(scheme, host, url.port ?? 0)
        return Store.settings.object(forKey: SiteNotifications.key(site)) as? Bool == true
    }

    /// What the page is in the middle of that letting it go would cut off:
    /// the part of staying awake that closing a tab asks too (Closing.swift).
    func busy(_ tab: Tab) -> String? {
        // Asleep, a tab lets its peek go (see sleep): not while the peek is
        // in the middle of something either.
        if let peek = peekPage(for: tab), let reason = busy(peek) { return "its peek, \(reason)" }
        if DevToolsPackages.busy(tab) { return "a developer tool is open" }
        if keepsAwake(tab) { return "kept awake for this site" }
        if tab.noisy { return "playing sound" }
        if tab.floating || floating == tab.id || pictured == tab.id { return "its video is out" }
        if let web = tab.built {
            if web.cameraCaptureState != .none || web.microphoneCaptureState != .none { return "on a call" }
            if #available(macOS 15.4, *), ExtensionCapture.screen(web) { return "recording the screen" }
            if downloading.contains(where: { $0.webView === web }) { return "downloading" }
        }
        if heldDialogs[tab.id]?.isEmpty == false || paneQuestions.contains(where: { $0.tab == tab.id }) {
            return "a question waiting"
        }
        // A sign-in window hands its answer back to the page that opened it.
        if let pair = activeSplit {
            if tabs.contains(where: { pair.contains($0.id) && $0.opener == tab.id }) {
                return "the page on screen came from it"
            }
        } else if active?.opener == tab.id {
            return "the page on screen came from it"
        }
        return nil
    }

    /// What keeps a tab awake, or open, for its typing, if anything:
    /// something typed and not sent in its page, or in its peek, which goes
    /// when the tab sleeps or closes (see Closing.swift).
    func holdsTyped(_ tab: Tab, done: @escaping (String?) -> Void) {
        tab.unsaved { [weak self, weak tab] typed in
            if typed { return done("holding something typed") }
            guard let self, let tab, let peek = self.peekPage(for: tab) else { return done(nil) }
            peek.unsaved { done($0 ? "its peek, holding something typed" : nil) }
        }
    }

    /// Asks the page whether it holds anything typed, pictures it, then lets
    /// it go — looking again at each step, since each takes a moment and you
    /// may have gone back to the tab in the meantime.
    func sleep(_ tab: Tab, done: ((String) -> Void)? = nil) {
        if let reason = awake(because: tab) {
            done?(reason)
            return
        }
        let web = tab.built, document = tab.documentGeneration, touched = tab.touched
        holdsTyped(tab) { [weak self, weak tab] typed in
            guard let self, let tab else { done?("gone"); return }
            if let typed {
                done?(typed)
                return
            }
            if let reason = self.awake(because: tab) {
                done?(reason)
                return
            }
            tab.snapshot { [weak self, weak tab] picture in
                guard let self, let tab else { done?("gone"); return }
                if let reason = self.awake(because: tab) {
                    done?(reason)
                    return
                }
                KeptPlace.capture(tab) { [weak self, weak tab] place in
                    guard let self, let tab else { done?("gone"); return }
                    if let reason = self.awake(because: tab) {
                        done?(reason)
                        return
                    }
                    KeptSession.capture(tab) { [weak self, weak tab] storage in
                        guard let self, let tab else { done?("gone"); return }
                        // Something may have been typed, or the page moved
                        // on, while the picture was taken and the page read.
                        self.holdsTyped(tab) { [weak self, weak tab] typed in
                            guard let self, let tab else { done?("gone"); return }
                            if tab.built !== web || tab.documentGeneration != document || tab.touched != touched {
                                done?("page changed")
                                return
                            }
                            if let typed {
                                done?(typed)
                                return
                            }
                            if let reason = self.awake(because: tab) {
                                done?(reason)
                                return
                            }
                            KeptPlace.remember(place, for: tab, in: self)
                            KeptSession.remember(storage, for: tab, in: self)
                            // Its peek goes with its page: kept, it would hold
                            // a whole page open for a tab holding none.
                            self.closePeek(for: tab)
                            tab.sleep(picture: picture)
                            done?("asleep")
                        }
                    }
                }
            }
        }
    }
}

// A tab wakes where it was in a page that scrolls inside itself.
//
// The view made to wake a tab brings back the window's scroll with its
// history (interactionState), and nothing else. Most web apps, a long
// document in an online editor among them, keep the window still and scroll
// one big element of their own, so the page woke at its top.
//
// So, as the page falls asleep, the largest element scrolled inside it
// leaves where it was and how to find it again: its id, or its place under
// the nearest ancestor that has one, and its tag and classes. The woken page
// looks for it from its start, for a few seconds, since an app draws it
// late, and puts it back there once it is tall enough. Only on the same
// address; never once you have scrolled, clicked or typed; never once the
// page has moved the element itself; and only for the woken document, not a
// later one in the tab (dropped as it commits). Held in memory only.
@MainActor
enum KeptPlace {
    static func forget(_ tab: Tab) { kept[tab.id] = nil }

    /// Each sleeping tab's `[address, path, classes, top, left]` as JSON.
    private static var kept: [Tab.ID: String] = [:]

    private static let read = """
        (() => {
          try {
            const view = innerWidth * innerHeight;
            let best = null, area = 0;
            const walk = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_ELEMENT);
            for (let el = walk.currentNode, n = 0; el && n < 60000; el = walk.nextNode(), n++) {
              if (el === document.body || el === document.documentElement) continue;
              if (!(el.scrollTop > 0 || el.scrollLeft > 0)) continue;
              const a = el.clientWidth * el.clientHeight;
              if (a > area) { best = el; area = a; }
            }
            // Not a menu or a list off to the side: a quarter of the page at least.
            if (!best || area < view / 4) return null;
            const step = (el) => {
              let i = 1;
              for (let s = el.previousElementSibling; s; s = s.previousElementSibling) if (s.tagName === el.tagName) i++;
              return el.tagName.toLowerCase() + ':nth-of-type(' + i + ')';
            };
            const parts = [];
            let el = best;
            for (; el && el !== document.documentElement; el = el.parentElement) {
              if (el.id && document.querySelectorAll('#' + CSS.escape(el.id)).length === 1) {
                parts.unshift('#' + CSS.escape(el.id));
                break;
              }
              parts.unshift(step(el));
            }
            if (!el || el === document.documentElement) parts.unshift('html');
            const classes = [...best.classList].map((c) => '.' + CSS.escape(c)).join('');
            const like = classes ? best.tagName.toLowerCase() + classes : '';
            return JSON.stringify([location.href, parts.join(' > '), like, best.scrollTop, best.scrollLeft]);
          } catch (e) { return null; }
        })()
        """

    /// Read the page before its view goes. A page that doesn't answer, or
    /// answers with more than a place needs, keeps nothing.
    static func capture(_ tab: Tab, then: @escaping (String?) -> Void) {
        guard let web = tab.built else { return then(nil) }
        web.evaluateJavaScript(read, in: nil, in: Web.world) { result in
            let json = (try? result.get()) as? String
            then(json.flatMap { $0.utf8.count <= 16 * 1024 ? $0 : nil })
        }
    }

    /// Kept for the tab, and nothing any more for tabs no longer open in
    /// any window: every window's sleeping tabs share this.
    static func remember(_ place: String?, for tab: Tab, in browser: Browser) {
        let open = Set((Browsers.all + [browser]).flatMap { $0.tabs + $0.parkedTabs }.map(\.id))
        kept = kept.filter { open.contains($0.key) }
        kept[tab.id] = place
    }

    /// For the woken tab's next document (Tab.arm), from its start.
    static func script(for tab: Tab) -> String? {
        guard let json = kept[tab.id] else { return nil }
        return """
            (() => {
              try {
                const [href, path, like, top, left] = \(json);
                if (location.href !== href) return;
                let done = false, placed = null, timer = 0, settled = 0;
                const kinds = ['wheel', 'keydown', 'mousedown', 'pointerdown', 'touchstart'];
                const stop = () => {
                  done = true; clearInterval(timer);
                  for (const t of kinds) removeEventListener(t, person, true);
                };
                // Yours, not one the page made up.
                const person = (e) => { if (e.isTrusted) stop(); };
                for (const t of kinds) addEventListener(t, person, true);
                // By its place, unless something else of its kind now
                // stands there (the page laid out again): then by its tag
                // and classes, when only one element has them.
                const find = () => {
                  let el = null;
                  try { el = document.querySelector(path); } catch (e) {}
                  try { if (el && like && !el.matches(like)) el = null; } catch (e) {}
                  if (!el && like) { try { const all = document.querySelectorAll(like); if (all.length === 1) el = all[0]; } catch (e) {} }
                  return el;
                };
                const end = Date.now() + 8000;
                const look = () => {
                  if (done) return;
                  if (Date.now() > end) return stop();
                  const el = find();
                  if (!el) return;
                  const now = [el.scrollTop, el.scrollLeft];
                  // Moved by the page itself since: its place, not ours.
                  if (placed ? (now[0] !== placed[0] || now[1] !== placed[1]) && (now[0] || now[1])
                             : (now[0] || now[1])) return stop();
                  if (el.scrollHeight - el.clientHeight < top || el.scrollWidth - el.clientWidth < left) return;
                  el.scrollTop = top; el.scrollLeft = left;
                  placed = [el.scrollTop, el.scrollLeft];
                  // There, and stays there a moment: an app that lays out
                  // again may move it back to the top.
                  if (placed[0] === top && placed[1] === left && !settled) settled = Date.now();
                  if (settled && Date.now() - settled > 1500) stop();
                };
                timer = setInterval(look, 100);
                addEventListener('DOMContentLoaded', look);
              } catch (e) {}
            })();
            """
    }

    /// The woken page committed (Tab.didCommit): its place goes, and the
    /// answer says the tab should arm again without it.
    static func committed(_ tab: Tab) -> Bool {
        guard kept[tab.id] != nil, let url = tab.built?.url, url.absoluteString != "about:blank" else { return false }
        kept[tab.id] = nil
        return true
    }
}

// A tab keeps its sessionStorage through sleep.
//
// The view made to wake a tab brings its history and scroll back, but it
// starts a new browsing session, and sessionStorage goes with the old one.
// Some sites keep a draft, a form half filled or a step of a checkout only
// there, so waking lost it. WebKit has no way to hand sessionStorage from
// one view to the next, so the page's own is read as it falls asleep and
// written back as it wakes, before any of its scripts run.
//
// The page itself only: frames inside it lose theirs, as before. Not for a
// private tab, so nothing of one is held after its view goes. Not past
// `cap`: sleep is there to give memory back. Held in memory only, never in
// the session file, and only until the woken page commits; a later page in
// the same tab never gets it, so nothing the page cleared since comes back.
// Read and written in Eden's world, where a page can't stand in for the
// functions used, and storage is the same in every world.
@MainActor
enum KeptSession {
    static func forget(_ tab: Tab) { kept[tab.id] = nil }

    /// What a sleeping tab's page had, `[origin, [[key, value], …]]` as
    /// JSON, and the store it had it in: a tab moved to a space with sign-ins
    /// of its own wakes in another store, and what one space's page kept
    /// never goes into another's.
    private struct Kept {
        let json: String
        weak var store: WKWebsiteDataStore?
    }
    private static var kept: [Tab.ID: Kept] = [:]

    /// Past this, a page's storage isn't kept: about half a megabyte.
    static let cap = 512 * 1024

    private static let read = """
        (() => {
          try {
            const s = sessionStorage;
            if (!s.length) return null;
            const items = [];
            for (let i = 0; i < s.length; i++) { const k = s.key(i); items.push([k, s.getItem(k)]); }
            return JSON.stringify([location.origin, items]);
          } catch (e) { return null; }
        })()
        """

    /// Read the page before its view goes. A private tab, or a page that
    /// doesn't answer or holds more than `cap`, keeps nothing.
    static func capture(_ tab: Tab, then: @escaping (String?) -> Void) {
        guard !tab.shy, let web = tab.built else { return then(nil) }
        web.evaluateJavaScript(read, in: nil, in: Web.world) { result in
            let json = (try? result.get()) as? String
            then(json.flatMap { $0.utf8.count <= cap ? $0 : nil })
        }
    }

    /// Kept for the tab once it does go to sleep, and nothing any more for
    /// tabs no longer open in any window.
    static func remember(_ storage: String?, for tab: Tab, in browser: Browser) {
        let open = Set((Browsers.all + [browser]).flatMap { $0.tabs + $0.parkedTabs }.map(\.id))
        kept = kept.filter { open.contains($0.key) }
        kept[tab.id] = storage.map { Kept(json: $0, store: tab.store) }
    }

    /// For the woken tab's next document (Tab.arm), ahead of its scripts:
    /// only in the same store and for the same origin, and only into a
    /// session that's still empty.
    static func script(for tab: Tab) -> String? {
        guard let found = kept[tab.id] else { return nil }
        guard let store = found.store, store === tab.store else {
            kept[tab.id] = nil
            return nil
        }
        let json = found.json
        return """
            (() => {
              try {
                const [origin, items] = \(json);
                if (location.origin !== origin || sessionStorage.length) return;
                for (const [k, v] of items) sessionStorage.setItem(k, v);
              } catch (e) {}
            })();
            """
    }

    /// The woken page committed (Tab.didCommit): its copy goes, and the
    /// answer says the tab should arm again without it. A blank page on the
    /// way there doesn't count.
    static func committed(_ tab: Tab) -> Bool {
        guard kept[tab.id] != nil, let url = tab.built?.url, url.absoluteString != "about:blank" else { return false }
        kept[tab.id] = nil
        return true
    }
}
