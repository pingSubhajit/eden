import EdenCore
import AppKit
import WebKit
import XCTest
@testable import Eden

/// mailto: links read as RFC 6068 has them, and the webmail compose pages
/// made from them (Webmail.swift).
final class WebmailTests: XCTestCase {
    private func draft(_ text: String) -> MailDraft {
        guard let draft = MailDraft(string: text) else { XCTFail("Expected a mailto link"); return MailDraft() }
        return draft
    }
    private func query(_ url: URL) -> [String: String] {
        var out: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] { out[item.name] = item.value ?? "" }
        return out
    }

    func testOnlyMailto() {
        XCTAssertNil(MailDraft(string: "https://example.com"))
        XCTAssertNil(MailDraft(string: "mail:a@b.c"))
        XCTAssertEqual(MailDraft(string: "MAILTO:a@example.com")?.to, ["a@example.com"])
        XCTAssertEqual(MailDraft(string: "mailto:"), MailDraft())
    }

    func testRecipients() {
        let d = draft("mailto:a@example.com,%20b@example.com?to=c@example.com&cc=d@example.com,e@example.com&bcc=f@example.com&CC=g@example.com")
        XCTAssertEqual(d.to, ["a@example.com", "b@example.com", "c@example.com"])
        XCTAssertEqual(d.cc, ["d@example.com", "e@example.com", "g@example.com"])
        XCTAssertEqual(d.bcc, ["f@example.com"])
    }

    func testPlusIsAPlus() {
        let d = draft("mailto:user+tag@example.com?subject=1+1%3D2")
        XCTAssertEqual(d.to, ["user+tag@example.com"])
        XCTAssertEqual(d.subject, "1+1=2")
    }

    func testEncodedAndUnicode() {
        let d = draft("mailto:%E5%BC%A0@example.com?subject=Caf%C3%A9%20%26%20cr%C3%A8me%20%F0%9F%8E%89&body=a%26b%3Dc%23d%3Fe%25")
        XCTAssertEqual(d.to, ["张@example.com"])
        XCTAssertEqual(d.subject, "Café & crème 🎉")
        XCTAssertEqual(d.body, "a&b=c#d?e%")
    }

    func testNewlines() {
        let d = draft("mailto:a@example.com?subject=one%0D%0Atwo&body=line%201%0D%0Aline%202%0Aline%203")
        XCTAssertEqual(d.subject, "one two")
        XCTAssertEqual(d.body, "line 1\nline 2\nline 3")
    }

    func testFirstSubjectAndBadEncoding() {
        let d = draft("mailto:a@example.com?subject=first&subject=second&body=100%&x-other=1")
        XCTAssertEqual(d.subject, "first")
        XCTAssertEqual(d.body, "100%")
    }

    func testFragmentAndEmptyAddresses() {
        let d = draft("mailto:,a@example.com,,?cc=#ignored")
        XCTAssertEqual(d.to, ["a@example.com"])
        XCTAssertEqual(d.cc, [])
    }

    func testControlCharactersDropAnAddress() {
        let d = draft("mailto:a@example.com%0D%0ABcc:evil@example.com")
        XCTAssertEqual(d.to, [])
    }

    func testRecipientCap() {
        let many = (0..<80).map { "p\($0)@example.com" }.joined(separator: ",")
        XCTAssertEqual(draft("mailto:" + many).to.count, MailDraft.maxRecipients)
    }

    func testGmail() throws {
        let url = try XCTUnwrap(Webmail.gmail.compose(draft("mailto:a@example.com,user+tag@example.com?cc=c@example.com&bcc=d@example.com&subject=Hi%20%26%20bye&body=x%3Dy%0D%0Anext%20line%20%2B%20%C3%A9")))
        XCTAssertTrue(url.absoluteString.hasPrefix("https://mail.google.com/mail/?view=cm&fs=1&to="))
        let q = query(url)
        XCTAssertEqual(q["to"], "a@example.com,user+tag@example.com")
        XCTAssertEqual(q["cc"], "c@example.com")
        XCTAssertEqual(q["bcc"], "d@example.com")
        XCTAssertEqual(q["su"], "Hi & bye")
        XCTAssertEqual(q["body"], "x=y\nnext line + é")
        // A `+` in an address is %2B, so the server can't read it as a space.
        XCTAssertTrue(url.absoluteString.contains("user%2Btag%40example.com"))
    }

    func testNoInjection() throws {
        // Values that try to end their parameter and start another.
        let url = try XCTUnwrap(Webmail.outlook.compose(MailDraft(to: ["a@example.com&cc=evil@example.com"], subject: "x&to=evil@example.com#frag", body: "?body=no")))
        let q = query(url)
        XCTAssertEqual(q.keys.sorted(), ["body", "subject", "to"])
        XCTAssertEqual(q["to"], "a@example.com&cc=evil@example.com")
        XCTAssertEqual(q["subject"], "x&to=evil@example.com#frag")
        XCTAssertEqual(q["body"], "?body=no")
        XCTAssertNil(url.fragment)
    }

    func testOutlookAndFastmail() {
        let d = draft("mailto:a@example.com?subject=S&body=B")
        XCTAssertEqual(Webmail.outlook.compose(d)?.absoluteString, "https://outlook.live.com/mail/0/deeplink/compose?to=a%40example.com&subject=S&body=B")
        XCTAssertEqual(Webmail.fastmail.compose(d)?.absoluteString, "https://app.fastmail.com/mail/compose?to=a%40example.com&subject=S&body=B")
        XCTAssertEqual(Webmail.gmail.compose(MailDraft())?.absoluteString, "https://mail.google.com/mail/?view=cm&fs=1")
        XCTAssertNil(Webmail.none.compose(d))
    }

    func testProton() throws {
        let url = try XCTUnwrap(Webmail.proton.compose(draft("mailto:user+tag@example.com?cc=c@example.com&subject=Hi%20%26%20bye&body=a%0D%0Ab")))
        XCTAssertTrue(url.absoluteString.hasPrefix("https://mail.proton.me/inbox#mailto=mailto%3A"))
        // Proton decodes the fragment once and reads a mailto: back.
        let fragment = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedFragment)
        let inner = try XCTUnwrap(fragment.dropFirst("mailto=".count).removingPercentEncoding)
        XCTAssertEqual(MailDraft(string: inner), MailDraft(to: ["user+tag@example.com"], cc: ["c@example.com"], subject: "Hi & bye", body: "a\nb"))
    }

    func testLengthCap() throws {
        let body = String(repeating: "é and more text ", count: 2000)
        for mail in [Webmail.gmail, .outlook, .fastmail, .proton] {
            let url = try XCTUnwrap(mail.compose(MailDraft(to: ["a@example.com"], subject: "S", body: body)))
            XCTAssertLessThanOrEqual(url.absoluteString.utf8.count, MailDraft.maxLength, mail.rawValue)
            XCTAssertGreaterThan(url.absoluteString.utf8.count, MailDraft.maxLength - 200, mail.rawValue)
        }
        // A short one is never cut.
        let short = try XCTUnwrap(Webmail.gmail.compose(MailDraft(body: "short")))
        XCTAssertEqual(query(short)["body"], "short")
    }

    func testRejectsOversizeRecipientsWithoutASecondHandler() {
        let tooLong = MailDraft(to: [String(repeating: "x", count: MailDraft.maxLength) + "@example.com"])
        for mail in Webmail.allCases { XCTAssertNil(mail.compose(tooLong)) }
    }

    func testComposeAndSignInAddressesContainDrafts() throws {
        for mail in Webmail.allCases where mail != .none {
            let url = try XCTUnwrap(mail.compose(MailDraft(subject: "A & B")))
            XCTAssertTrue(Webmail.containsDraft(url))
            let redirect = URL(string: "https://example.org/login?continue=" + MailDraft.encode(url.absoluteString))
            XCTAssertTrue(Webmail.containsDraft(redirect))
        }
        XCTAssertTrue(Webmail.containsDraft(URL(string: "https://mail.google.com/mail/u/0/?fs=1&view=cm&body=sample")))
        XCTAssertFalse(Webmail.containsDraft(URL(string: "https://mail.google.com/mail/u/0/#inbox")))
    }
}

@MainActor
final class MailRoutingTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "mail-routing-\(getpid())", 1)
        super.setUp()
    }

    func testDefaultIsOptInAndInvalidPreferencesUseSystemMail() throws {
        let key = "mail.webmail"
        let saved = Store.settings.object(forKey: key)
        defer { Store.settings.set(saved, forKey: key) }
        Store.settings.removeObject(forKey: key)
        let prefs = Preferences()
        let row = try XCTUnwrap(SettingsIndex.item("mail.default"))
        XCTAssertEqual(prefs.webmail, .none)
        XCTAssertFalse(SettingsIndex.applies(row, prefs))
        prefs.webmail = .fastmail
        XCTAssertTrue(SettingsIndex.applies(row, prefs))
        XCTAssertEqual(Preferences().webmail, .fastmail)
        Store.settings.set("unknown", forKey: key)
        XCTAssertEqual(Preferences().webmail, .none)
    }

    func testOnlySupportedSchemesEnterFromOtherApps() throws {
        for link in ["MAILTO:a@example.com", "https://example.com", "http://example.com", "file:///tmp/page.html"] {
            XCTAssertTrue(Links.takes(try XCTUnwrap(URL(string: link))))
        }
        for link in ["httpother://example.com", "tel:123", "javascript:void(0)"] {
            XCTAssertFalse(Links.takes(try XCTUnwrap(URL(string: link))))
        }
    }

    func testSystemMailCannotLoopToAnotherEdenBuild() {
        let copy = URL(fileURLWithPath: "/Applications/Other.app")
        XCTAssertTrue(Mail.isEden(Bundle.main.bundleURL, id: nil))
        XCTAssertTrue(Mail.isEden(copy, id: "com.subhajit.eden.beta"))
        XCTAssertTrue(Mail.isEden(copy, id: "com.subhajit.eden"))
        XCTAssertFalse(Mail.isEden(copy, id: "com.apple.mail"))
    }

    func testDraftAndRedirectStayOutOfHistorySessionsAndSync() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let url = try XCTUnwrap(Webmail.gmail.compose(MailDraft(subject: "draft")))
        let previous = browser.prefs.lazyTabs
        browser.prefs.lazyTabs = true
        defer { browser.prefs.lazyTabs = previous }
        let tab = browser.open(url, foreground: false, mayWait: true)
        for address in [url, try XCTUnwrap(URL(string: "https://example.org/sign-in"))] {
            tab.setAddressOptimistically(address)
            XCTAssertTrue(tab.omitsHistory)
            XCTAssertNil(Sync.page(of: tab, in: browser.spaceID))
            XCTAssertNil(tab.keepsake)
            browser.archive(tab)
            XCTAssertFalse(browser.archive.tabs.contains { $0.url == address })
            XCTAssertFalse(browser.allRows(keeping: true).values.flatMap(\.tabs).contains { $0.url == address.absoluteString })
        }
        browser.close(tab)
        XCTAssertFalse(browser.ghosts.contains { $0.was == tab.id })
    }

    func testRevisitingAnUnknownComposeRedirectAfterTypingAnotherAddress() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = Tab()
        defer { tab.close() }
        let draft = try XCTUnwrap(Webmail.gmail.compose(MailDraft(subject: "draft")))
        let redirected = try XCTUnwrap(URL(string: "https://example.org/account/write?body=sample"))
        tab.setAddressOptimistically(draft)
        tab.setAddressOptimistically(redirected)
        tab.go(to: try XCTUnwrap(URL(string: "about:blank")))
        XCTAssertFalse(tab.omitsHistory)
        tab.setAddressOptimistically(redirected)
        XCTAssertTrue(tab.omitsHistory)
        XCTAssertNil(Sync.page(of: tab, in: browser.spaceID))
        XCTAssertNil(tab.keepsake)
    }

    func testDuplicatingARedirectedDraftAndItsGroup() throws {
        _ = NSApplication.shared
        let server = try LocalPageServer(["/write": .init(type: "text/html", body: "Compose")])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let draft = try XCTUnwrap(Webmail.gmail.compose(MailDraft(subject: "draft")))
        let original = browser.open(server.url("/write"), foreground: true)
        original.setAddressOptimistically(draft)
        original.setAddressOptimistically(server.url("/write"))
        let id = browser.addTabGroup(containing: original)
        browser.duplicateTabGroup(id)
        let group = try XCTUnwrap(browser.tabGroups.first { $0.id != id })
        let member = try XCTUnwrap(browser.tabs(in: group.id).first)
        browser.duplicate([original])
        let copy = try XCTUnwrap(browser.active)
        XCTAssertFalse(copy === original)
        browser.newTab()
        let offer = try XCTUnwrap(browser.openPages(matching: "write").first)
        let before = Set(browser.tabs.map(\.id))
        browser.openInBackground(offer)
        let background = try XCTUnwrap(browser.tabs.first { !before.contains($0.id) })
        for tab in [member, copy, background] {
            XCTAssertTrue(tab.omitsHistory)
            XCTAssertNil(Sync.page(of: tab, in: browser.spaceID))
        }
    }

    func testPrivateComposeSharesOnlyItsSourceStore() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let source = Tab(shy: true)
        let url = try XCTUnwrap(Webmail.proton.compose(MailDraft(body: "private")))
        let tab = browser.openCompose(url, beside: source)
        XCTAssertTrue(tab.shy)
        XCTAssertTrue(tab.store === source.store)
        XCTAssertFalse(tab.store.isPersistent)
        XCTAssertNil(tab.opener)
    }
}
