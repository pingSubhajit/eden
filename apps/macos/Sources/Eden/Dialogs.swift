import EdenCore
import AppKit
import os
import WebKit

// The questions a page is allowed to ask, and the answers it gets.
//
// WebKit does nothing with alert(), confirm(), prompt(), a file input or a
// password-protected site unless somebody answers for them — and "nothing"
// means confirm() is always false, so "leave without saving?" leaves, and a
// file picker that never opens. Each one here is the system's own sheet on the
// window the page is in, which is what every other browser on this Mac shows.

/// A question held for a tab in the background. WebKit wants every one of
/// them answered; one let go without being shown answers as dismissed.
/// Shown by the window the tab is in by then, which may not be the one it
/// was asked in (Browser.carry).
@MainActor
final class HeldQuestion {
    private let show: (Browser) -> Void
    private var drop: (() -> Void)?

    init(show: @escaping (Browser) -> Void, drop: @escaping () -> Void) {
        self.show = show
        self.drop = drop
    }

    func present(in browser: Browser) {
        // A dismissed or already presented question must not be shown again.
        guard drop != nil else { return }
        drop = nil
        show(browser)
    }

    func dismiss() {
        let drop = drop
        self.drop = nil
        drop?()
    }

    deinit { drop?() }
}

/// A question from a page of the pair on screen, drawn over that page alone
/// (see PaneQuestionCard), so the other page goes on working. Answered
/// exactly once, whatever happens to it: WebKit wants every one answered,
/// and answering twice would crash the page. Let go unanswered — the page
/// closed, gone elsewhere, Split View turned off — it answers as dismissed.
@MainActor
final class PaneQuestion: Identifiable {
    enum Kind: Equatable { case alert, confirm, prompt(String) }

    let id = UUID()
    let tab: Tab.ID
    /// The site asking: the frame's own origin, never the page's address,
    /// so a frame from another site is named as itself.
    let host: String
    let message: String
    let kind: Kind
    let asked = Date()
    private var reply: ((Bool, String?) -> Void)?

    init(tab: Tab.ID, host: String, message: String, kind: Kind, reply: @escaping (Bool, String?) -> Void) {
        self.tab = tab
        self.host = host
        self.message = message
        self.kind = kind
        self.reply = reply
    }

    var open: Bool { reply != nil }

    func answer(ok: Bool, text: String? = nil) {
        let reply = reply
        self.reply = nil
        reply?(ok, text)
    }

    deinit { reply?(false, nil) }
}

extension Browser {
    // MARK: - asked over one page of a pair

    /// The tab asking, when it is a page of the pair on screen: its question
    /// goes over it, not over the window.
    private func paneAsking(_ webView: WKWebView) -> Tab? {
        guard let pair = activeSplit,
              let tab = tabs.first(where: { $0.built === webView }), pair.contains(tab.id) else { return nil }
        return tab
    }

    private func askInPane(_ tab: Tab, frame: WKFrameInfo, message: String, kind: PaneQuestion.Kind,
                           reply: @escaping (Bool, String?) -> Void) {
        let host = frame.securityOrigin.host
        paneQuestions.append(PaneQuestion(tab: tab.id, host: host, message: message, kind: kind, reply: reply))
    }

    /// The card's buttons, and the bench.
    func answer(_ question: PaneQuestion, ok: Bool, text: String? = nil) {
        question.answer(ok: ok, text: text)
        paneQuestions.removeAll { $0.id == question.id }
    }

    /// A page closed, gone to another address, or out of Split View: what it
    /// asked is answered as dismissed.
    func dropQuestions(for tab: Tab.ID? = nil) {
        let dropping = paneQuestions.filter { tab == nil || $0.tab == tab }
        guard !dropping.isEmpty else { return }
        paneQuestions.removeAll { question in dropping.contains { $0.id == question.id } }
        for question in dropping { question.answer(ok: false) }
    }

    /// The questions held for a tab come to be shown, a moment after it
    /// came in front: only if it still is (`inFront`). Kept in the queue
    /// until then, not taken out as it came: a tab left again at once, as
    /// an extension moving tabs one by one leaves each for the next, had
    /// its questions shown over the tab after it, where Allow would answer
    /// for the wrong page; and a window closed meanwhile answers what is
    /// still queued (closeAll).
    func presentHeld(for id: Tab.ID, if inFront: (Browser) -> Bool) {
        guard inFront(self), let held = heldDialogs.removeValue(forKey: id) else { return }
        held.forEach { $0.present(in: self) }
    }

    // MARK: - alert, confirm, prompt

    /// A page's question goes over its own page only. One from a tab in the
    /// background — or in another space — waits until you go to that tab, as
    /// in Safari and Chrome: over the tab in front, a prompt() asking for a
    /// password would pass for that page's. A tab closed first gets the
    /// answer a dismissed dialog gives. A peek waiting on a tab that isn't
    /// on screen (see followPeek) waits the same way, until it is up again.
    @discardableResult
    func ask(from webView: WKWebView, show: @escaping (Browser) -> Void, drop: @escaping () -> Void) -> HeldQuestion? {
        let known = tabs + parkedTabs + allPeekPages
        // Questions from tabs that have gone some other way than close(_:).
        for id in heldDialogs.keys where !known.contains(where: { $0.id == id }) {
            heldDialogs.removeValue(forKey: id)?.forEach { $0.dismiss() }
        }
        guard let tab = known.first(where: { $0.built === webView }), tab.id != activeID,
              tab.id != peekTab?.id || !peekInFront else {
            show(self)
            return nil
        }
        let question = HeldQuestion(show: show, drop: drop)
        heldDialogs[tab.id, default: []].append(question)
        return question
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        // WebKit runs a page and the pages it opened in one process, and an
        // alert waiting for its answer stops every page in it: a video
        // meeting joined from a calendar's Join button froze, picture and
        // sound, at the calendar's reminder, held until you went to its tab.
        // An alert has no answer to give, so with a call in its process the
        // page goes on at once; its message is still shown as before.
        let answered = Dialogs.stopsCall(process: Stuck.process(of: webView), calls: Self.callProcesses)
        if answered { completionHandler() }
        let done: () -> Void = answered ? {} : completionHandler
        if let tab = paneAsking(webView) {
            return askInPane(tab, frame: frame, message: message, kind: .alert) { _, _ in done() }
        }
        ask(from: webView, show: { _ in
            let alert = Dialogs.alert(from: frame, saying: message)
            alert.addButton(withTitle: "OK")
            Dialogs.show(alert, over: webView) { _ in done() }
        }, drop: done)
    }

    /// The WebKit processes of the pages on a call (StageView.onCall), in
    /// every window, peeks and small windows included: a page opened from
    /// another window's tab can share its process.
    static var callProcesses: [pid_t] {
        let pages = Browsers.all.flatMap { $0.tabs + $0.parkedTabs + $0.allPeekPages }
            + LittleWindow.all.map(\.tab)
        return pages.compactMap { $0.built }.filter { StageView.onCall($0) }.compactMap { Stuck.process(of: $0) }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        if let tab = paneAsking(webView) {
            return askInPane(tab, frame: frame, message: message, kind: .confirm) { ok, _ in completionHandler(ok) }
        }
        ask(from: webView, show: { _ in
            let alert = Dialogs.alert(from: frame, saying: message)
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")
            Dialogs.show(alert, over: webView) { answer in
                completionHandler(answer == .alertFirstButtonReturn)
            }
        }, drop: { completionHandler(false) })
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        if let tab = paneAsking(webView) {
            return askInPane(tab, frame: frame, message: prompt, kind: .prompt(defaultText ?? "")) { ok, text in
                completionHandler(ok ? (text ?? "") : nil)
            }
        }
        ask(from: webView, show: { _ in
            let alert = Dialogs.alert(from: frame, saying: prompt)
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")
            let field = NSTextField(string: defaultText ?? "")
            field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
            Dialogs.show(alert, over: webView) { answer in
                completionHandler(answer == .alertFirstButtonReturn ? field.stringValue : nil)
            }
        }, drop: { completionHandler(nil) })
    }

    // MARK: - choosing a file

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping ([URL]?) -> Void
    ) {
        // Over its own page only, as its other questions are (see ask): a
        // page behind, or the other page of a pair, choosing a file would
        // have it chosen under the page you are looking at. A test run never
        // shows one — it would be a window on the screen of whoever is
        // working beside it — and is answered as cancelled.
        if Store.testing {
            Dialogs.askedInTest.append("Choose a file (\(frame.securityOrigin.host))")
            return completionHandler(nil)
        }
        ask(from: webView, show: { _ in
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = parameters.allowsDirectories
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection
            panel.resolvesAliases = true
            // The site the file goes to, named.
            let host = frame.securityOrigin.host
            panel.message = host.isEmpty ? "Choose a file for this page" : "Choose a file for \(host)"
            let finish: (NSApplication.ModalResponse) -> Void = { answer in
                completionHandler(answer == .OK ? panel.urls : nil)
            }
            if let window = Dialogs.window(for: webView) {
                panel.beginSheetModal(for: window, completionHandler: finish)
            } else {
                finish(panel.runModal())
            }
        }, drop: { completionHandler(nil) })
    }

    // MARK: - a site that asks who you are, or can't prove who it is

    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        switch space.authenticationMethod {
        case NSURLAuthenticationMethodServerTrust:
            trust(webView, challenge, completionHandler)
        case NSURLAuthenticationMethodHTTPBasic,
             NSURLAuthenticationMethodHTTPDigest,
             NSURLAuthenticationMethodNTLM:
            signIn(webView, challenge, completionHandler)
        default:
            completionHandler(.performDefaultHandling, nil)
        }
    }

    /// Every https connection comes through here, not only the broken ones,
    /// so the certificate is checked first and the system is left to it when
    /// it holds up. When it doesn't: this Mac itself — localhost and its
    /// loopback addresses, which nothing on the network can stand in for —
    /// is taken on trust; anything else, a .local name or a private address
    /// on the same Wi-Fi included, is asked about, once per certificate per
    /// launch, and only for the page itself, never for something a page
    /// pulled in.
    private func trust(
        _ webView: WKWebView,
        _ challenge: URLAuthenticationChallenge,
        _ completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        // Checked away from the main thread: the check may go to the network
        // (a missing intermediate, revocation) and wait on trustd, and a page
        // that opens dozens of connections as it loads asks for each one. On
        // the main thread every wait was the window's.
        Dialogs.evaluate(trust) { [weak self] trusted in
            if trusted { return completionHandler(.performDefaultHandling, nil) }
            guard let self else { return completionHandler(.cancelAuthenticationChallenge, nil) }
            self.untrusted(webView, challenge, trust, completionHandler)
        }
    }

    /// A certificate the system doesn't hold up (see `trust`).
    private func untrusted(
        _ webView: WKWebView,
        _ challenge: URLAuthenticationChallenge,
        _ trust: SecTrust,
        _ completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let host = challenge.protectionSpace.host.lowercased()
        if Dialogs.isLoopback(host) {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        // The exact certificate that was shown, not the site: another bad one
        // on the same name asks again. One that can't be told apart from
        // another is never let through.
        guard let excuse = CertificateExcuse(host: host, trust: trust) else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        if Dialogs.excused.contains(excuse) {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        // A picture, a script, a font from a site with a bad certificate is
        // simply not loaded. Only the page you asked for is worth a question.
        guard let tab = tab(for: webView),
              (tab.address?.host() ?? tab.pending?.host())?.lowercased() == host
        else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        // A gateway may be presenting its own certificate for this site.
        // Never grant trust on that basis or remember a refusal against the
        // real site. The login page itself still gets the usual warning.
        let portal = CaptivePortal.shared
        if !isPopup, portal.shouldConfirm(host, in: tab), let address = tab.address ?? tab.pending {
            let load = tab.loadGeneration
            let document = tab.documentGeneration
            Task { @MainActor [weak self, weak tab] in
                let intercepted = await portal.confirm()
                guard let self, let tab, self.tab(for: webView) === tab,
                      tab.loadGeneration == load, tab.documentGeneration == document,
                      (tab.address ?? tab.pending) == address else {
                    return completionHandler(.cancelAuthenticationChallenge, nil)
                }
                if intercepted, portal.mayBeIntercepted(host) {
                    if webView.isLoading { self.blockedByPortal(tab, at: address) }
                    completionHandler(.cancelAuthenticationChallenge, nil)
                } else {
                    self.askAboutCertificate(excuse, in: tab, webView: webView, trust: trust, completionHandler)
                }
            }
            return
        }
        askAboutCertificate(excuse, in: tab, webView: webView, trust: trust, completionHandler)
    }

    private func askAboutCertificate(
        _ excuse: CertificateExcuse, in tab: Tab, webView: WKWebView, trust: SecTrust,
        _ completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let host = excuse.host
        // One question for all the page's connections meeting this
        // certificate at once (TrustAnswers): this one waits on it if it is
        // up already, or takes the answer given a moment ago.
        let asker = tab.id
        let asks = TrustAnswers.shared.join(excuse, tab: asker) { ok in
            if ok {
                completionHandler(.useCredential, URLCredential(trust: trust))
            } else {
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
        }
        guard asks else { return }
        // Over its own tab only, as a page's own questions are (see ask).
        ask(from: webView, show: { _ in
            let alert = NSAlert()
            alert.messageText = "\(host) can't prove who it is"
            alert.informativeText = "Its certificate isn't trusted by this Mac. Someone could be reading what you send. Continue only if you know why it looks like this."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Go Back")
            alert.addButton(withTitle: "Continue Anyway")
            Dialogs.show(alert, over: webView) { answer in
                guard answer == .alertSecondButtonReturn else {
                    TrustAnswers.shared.answer(excuse, tab: asker, ok: false)
                    return
                }
                Dialogs.excused.insert(excuse)
                TrustAnswers.shared.answer(excuse, tab: asker, ok: true)
            }
        }, drop: { TrustAnswers.shared.answer(excuse, tab: asker, ok: false) })
    }

    /// A site behind a name and a password — a staging server, a router. One
    /// wrong answer gets another go; the second is taken as "not for me".
    private func signIn(
        _ webView: WKWebView,
        _ challenge: URLAuthenticationChallenge,
        _ completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.previousFailureCount < 2 else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        // A tab behind yours asking for a name and a password would put the
        // question over the page you are looking at, where it would pass for
        // that page's. It waits for its own tab, as a page's questions do.
        ask(from: webView, show: { browser in
            browser.askSignIn(webView, challenge, completionHandler)
        }, drop: { completionHandler(.cancelAuthenticationChallenge, nil) })
    }

    private func askSignIn(
        _ webView: WKWebView,
        _ challenge: URLAuthenticationChallenge,
        _ completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        let alert = NSAlert()
        alert.messageText = "\(space.host) asks you to sign in"
        alert.informativeText = space.realm.map { "“\($0)”" } ?? "The site wants a name and a password."
        if challenge.previousFailureCount > 0 {
            alert.informativeText += "\nThat wasn't accepted — try again."
        }
        alert.addButton(withTitle: "Sign In")
        alert.addButton(withTitle: "Cancel")

        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 56))
        let name = NSTextField(frame: NSRect(x: 0, y: 32, width: 260, height: 24))
        name.placeholderString = "Name"
        let pass = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        pass.placeholderString = "Password"
        // One line each, scrolling sideways: a long name or password
        // wrapped onto lines the field is too short to show.
        for field in [name, pass] {
            field.cell?.usesSingleLineMode = true
            field.cell?.wraps = false
            field.cell?.isScrollable = true
        }
        name.nextKeyView = pass
        box.addSubview(name)
        box.addSubview(pass)
        alert.accessoryView = box
        alert.window.initialFirstResponder = name

        Dialogs.show(alert, over: webView) { answer in
            guard answer == .alertFirstButtonReturn else {
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }
            completionHandler(
                .useCredential,
                URLCredential(user: name.stringValue, password: pass.stringValue, persistence: .forSession)
            )
        }
    }

    // MARK: - a page whose process went away

    /// WebKit runs each page in a process of its own, and the system kills
    /// those under memory pressure — background tabs first. Left alone, the
    /// tab shows white until somebody thinks to reload. Saying so, with the
    /// one thing worth offering, is what the failure view is for.
    ///
    /// WebKit's private form of the callback, which says why the process
    /// went (see PageEnd). Answered, WebKit calls it in place of the public
    /// one below, which stays for a WebKit that doesn't know this one.
    @objc(_webView:webContentProcessDidTerminateWithReason:)
    func webView(_ webView: WKWebView, webContentProcessDidTerminateWithReason reason: Int) {
        pageProcessEnded(webView, PageEnd(webKit: reason))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageProcessEnded(webView, .unknown)
    }

    /// Said in the system log, so a page that kept reloading or went white
    /// can be traced afterwards to why: the reason, and what was done about
    /// it. The site stays private there; the reason doesn't.
    private static let pageLog = Logger(subsystem: "com.subhajit.eden.beta", category: "Pages")

    private func pageProcessEnded(_ webView: WKWebView, _ end: PageEnd) {
        cancelDisplay(for: webView)
        // A peek's, a small window's and another space's page too
        // (popupTab), not only this space's row, or those stayed white.
        guard let tab = popupTab(for: webView) else { return }
        tab.resetCapture()
        dropQuestions(for: tab.id)
        // Questions held for when it's shown went with the page; shown later,
        // a dead page's confirm() would come up over the reloaded one.
        heldDialogs.removeValue(forKey: tab.id)?.forEach { $0.dismiss() }
        let host = tab.address?.host() ?? ""
        // Ended by a reload of a page that had stopped answering, which is
        // loading it again already: nothing to recover, and no crash to count.
        if tab.endedOnPurpose() {
            Self.pageLog.info("A page's process was ended on reload, having stopped answering, on \(host, privacy: .private)")
            return
        }
        // On screen, either half of a pair: straight back, a reload beats a
        // white page with a button on it — unless it keeps dying (see
        // recoverFromCrash). Behind another tab: the moment you come back to it.
        // A small window is on screen whenever it's open, and a peek whenever
        // it is up, not waiting on a tab that isn't on screen (followPeek
        // loads a waiting one again when it is back).
        let onScreen = visibleTabIDs.contains(tab.id)
            || (anyTab(for: webView) == nil && (tab === peekTab ? peekInFront : !peekWaits(tab)))
        let outcome: String
        if onScreen, !tab.isBlank {
            outcome = tab.recoverFromCrash(end) ? "loaded again" : "kept dying, left for Try again"
        } else {
            tab.stale = true
            outcome = "loaded again when shown"
        }
        Self.pageLog.error("A page's process ended (\(end.name, privacy: .public)) on \(host, privacy: .private): \(outcome, privacy: .public)")
    }
}

enum Dialogs {
    /// Whether a page waiting on an alert would stop a call: one of the
    /// pages on a call runs in its WebKit process. A page with no process to
    /// name stops nothing that can be told.
    static func stopsCall(process: pid_t?, calls: [pid_t]) -> Bool {
        guard let process else { return false }
        return calls.contains(process)
    }

    /// Bad certificates that were accepted, each for its site, for this
    /// launch only.
    static var excused = Set<CertificateExcuse>()

    /// Where a site's certificate is checked: never the main thread, which
    /// Apple's own documentation warns against, since the check can wait on
    /// the network.
    private static let trustQueue = DispatchQueue(label: "Eden.trust", qos: .userInitiated, attributes: .concurrent)

    /// Whether the system trusts `trust`, checked on `trustQueue`, answered
    /// on the main thread.
    static func evaluate(_ trust: SecTrust, then answer: @escaping @MainActor (Bool) -> Void) {
        trustQueue.async {
            let trusted = SecTrustEvaluateWithError(trust, nil)
            DispatchQueue.main.async { answer(trusted) }
        }
    }

    static func alert(from frame: WKFrameInfo, saying message: String) -> NSAlert {
        let alert = NSAlert()
        // The site's name as the title, so a page can't dress its message up
        // as one from the system or from the browser.
        let host = frame.securityOrigin.host
        alert.messageText = host.isEmpty ? "This page says" : host
        alert.informativeText = message
        alert.alertStyle = .informational
        return alert
    }

    /// The window the page is in, or the browser's window for a tab that
    /// isn't on stage right now.
    static func window(for webView: WKWebView) -> NSWindow? {
        webView.window ?? NSApp.mainWindow ?? NSApp.windows.first { $0.contentView != nil && $0.isVisible }
    }

    /// A test run's questions, in the order they would have been shown.
    static var askedInTest: [String] = []
    /// A test run's answer to them: Cancel, unless a test says otherwise.
    /// Nil holds each one, its answer kept in `heldInTest` for the test to
    /// give when it chooses.
    static var answerInTest: NSApplication.ModalResponse? = .cancel
    static var heldInTest: [(NSApplication.ModalResponse) -> Void] = []

    /// A form WebKit is about to send again with what was filled in. Send is
    /// the first button. One that reached the site the first time may be
    /// acted on twice, a payment taken twice.
    static func resend(to site: String?) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Send the Form Again?"
        alert.informativeText = "What you filled in goes to \(site ?? "the site") again. If it got there the first time, the site may act on it twice."
        alert.addButton(withTitle: "Send")
        alert.addButton(withTitle: "Cancel")
        return alert
    }

    static func show(
        _ alert: NSAlert,
        over webView: WKWebView,
        then finish: @escaping (NSApplication.ModalResponse) -> Void
    ) {
        // A test run never shows one — a sheet, or a window of its own for a
        // page without one, would be on the screen of whoever is working
        // beside it. What it would have asked is written down (bench probe),
        // and it is answered as if cancelled, or as a test asks.
        if Store.testing {
            askedInTest.append(alert.messageText)
            if let answer = answerInTest { finish(answer) } else { heldInTest.append(finish) }
            return
        }
        if let window = window(for: webView) {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    /// This Mac itself: a certificate here can only have been made here.
    /// Only the names that can't mean anything else: localhost, and the
    /// loopback addresses written as addresses — four numbers and nothing
    /// more, so 127.0.0.1.example.com is a website like any other.
    static func isLoopback(_ host: String) -> Bool {
        if host == "localhost" || host == "::1" || host == "[::1]" { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) else { return false }
        return parts[0] == "127"
    }
}
