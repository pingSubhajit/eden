import EdenCore
import Foundation
import Testing

/// The unread count a tab's hover card shows, read from its page's title:
/// a bracketed count at the very front once the page has put it in front
/// of the title it came with, one after an inbox's name on webmail, on
/// webmail only while the inbox itself is open, and nothing that may be
/// another number.
struct UnreadTests {
    private let chat = URL(string: "https://chat.example/rooms")
    private let inbox = URL(string: "https://mail.google.com/mail/u/0/#inbox")
    private let message = URL(string: "https://mail.google.com/mail/u/0/#inbox/FMfcgzQbgRnJ")

    /// `title` on a page at `address` that came titled `arrived`.
    private func read(_ title: String, at address: URL?, arrived: String) -> Unread? {
        Unread.read(title: title, arrived: arrived, address: address)
    }

    @Test func countsAtTheFrontOnceThePagePutsThemThere() {
        #expect(read("(3) Messages", at: chat, arrived: "Messages") == Unread(count: 3))
        #expect(read("(12) Feed", at: nil, arrived: "Feed") == Unread(count: 12))
        #expect(read("(12+) Chat", at: chat, arrived: "Chat") == Unread(count: 12, more: true))
        #expect(read("( 4 ) Server", at: chat, arrived: "Server") == Unread(count: 4))
        #expect(read("  (7) Home", at: chat, arrived: "Home ") == Unread(count: 7))
        #expect(read("(1,204) Feed", at: chat, arrived: "Feed") == Unread(count: 1204))
        #expect(read("(5 unread) Mail", at: chat, arrived: "Mail") == Unread(count: 5))
    }

    @Test func aTitleThatCameWithItsNumberIsNotCounting() {
        // As it came, changed from the number it came with, or with the
        // rest of it changed too: numbered for anything.
        #expect(read("(3) Chapter", at: chat, arrived: "(3) Chapter") == nil)
        #expect(read("(2) Chapter", at: chat, arrived: "(1) Chapter") == nil)
        #expect(read("(3) Messages", at: chat, arrived: "(1) Messages") == nil)
        #expect(read("(3) Chapter", at: chat, arrived: "") == nil)
        #expect(read("(4) Step two", at: chat, arrived: "(3) Step one") == nil)
        #expect(read("(3) Messages", at: chat, arrived: "Chats") == nil)
    }

    @Test func countsAfterTheInboxOnWebmail() {
        let came = "Inbox - someone@example.com - Mail"
        #expect(read("Inbox (3) - someone@example.com - Mail", at: inbox, arrived: came) == Unread(count: 3))
        // The inbox's own shape needs no change: only an inbox says it so.
        #expect(read("Inbox (3) - someone@example.com - Mail", at: inbox, arrived: "Inbox (3) - someone@example.com - Mail")
            == Unread(count: 3))
        #expect(read("Inbox (1,234) – someone@example.com – Mail", at: inbox, arrived: came) == Unread(count: 1234))
        #expect(read("Inbox (2.017) - someone@example.com - Mail", at: inbox, arrived: came) == Unread(count: 2017))
        #expect(read("Inbox (1\u{202F}234) | someone | Mail", at: URL(string: "https://mail.proton.me/u/0/inbox"),
                     arrived: came) == Unread(count: 1234))
        #expect(read("Inbox (6) | Mail", at: URL(string: "https://app.fastmail.com/mail/Inbox/?u=1a2b"), arrived: came)
            == Unread(count: 6))
        #expect(read("INBOX (8) - someone@example.com - Mail",
                     at: URL(string: "https://MAIL.GOOGLE.COM/mail/u/0/#inbox"), arrived: came) == Unread(count: 8))
        #expect(read("Boîte de réception (5) - someone@example.com - Mail", at: inbox, arrived: came)
            == Unread(count: 5))
        #expect(read("受信トレイ (4) - someone@example.com - Mail", at: inbox, arrived: came) == Unread(count: 4))
        #expect(read("Inbox (99+)", at: inbox, arrived: came) == Unread(count: 99, more: true))
        #expect(read("Inbox (3) - Mail", at: URL(string: "https://mail.google.com/mail/u/0/#inbox?compose=new"),
                     arrived: came) == Unread(count: 3))
        // The front's count, on the inbox and put there, wins; one it came
        // with is no more believed there than anywhere.
        #expect(read("(4) Inbox - Mail", at: inbox, arrived: "(2) Inbox - Mail") == nil)
        #expect(read("(4) Inbox (9) - Mail", at: inbox, arrived: "Inbox (9) - Mail") == Unread(count: 4))
        #expect(read("(4) Inbox - Mail", at: inbox, arrived: "Inbox - Mail") == Unread(count: 4))
    }

    @Test func aMessageOrAnotherFolderIsNoInbox() {
        // An open message's subject sits where the inbox's name or count
        // does, and can be anything.
        for title in ["Trip (2) - someone@example.com - Mail", "Film (2021) - someone@example.com - Mail",
                      "(2) Travel options - someone@example.com - Mail", "Inbox (2) - someone@example.com - Mail",
                      "Re: Inbox (3) - someone@example.com - Mail"] {
            #expect(read(title, at: message, arrived: "Inbox - someone@example.com - Mail") == nil, "\(title)")
        }
        // A folder or label of your own naming, even on the inbox's page.
        #expect(read("Work Stuff (8) - someone@example.com - Mail", at: inbox, arrived: "Inbox - Mail") == nil)
        // Another folder, or the site's own start, is not the inbox.
        for address in ["https://mail.google.com/mail/u/0/#label/Work", "https://mail.google.com/mail/u/0/",
                        "https://mail.proton.me/u/0/inbox/a1b2c3", "https://app.fastmail.com/mail/Inbox/T1.M2/1"] {
            #expect(read("Inbox (3) - Mail", at: URL(string: address), arrived: "Inbox - Mail") == nil, "\(address)")
            #expect(read("(3) Inbox - Mail", at: URL(string: address), arrived: "Inbox - Mail") == nil, "\(address)")
        }
    }

    @Test func aMailboxCountIsBelievedOnlyOnWebmail() {
        let came = "Inbox - someone@example.com - Mail"
        #expect(read("Inbox (3) - someone@example.com - Mail", at: URL(string: "https://example.com/inbox"),
                     arrived: came) == nil)
        #expect(read("Inbox (3) - someone@example.com - Mail", at: nil, arrived: came) == nil)
        #expect(read("Film (2021) - Reviews", at: URL(string: "https://films.example/dune"), arrived: "Film - Reviews")
            == nil)
    }

    @Test func nothingElseIsACount() {
        // Each put there by the page, as a count would be, and still none.
        let titles = [
            "(0) Messages", "(00) Messages", "(03) Messages", "(beta) Messages", "() Messages", "(3 Messages",
            "(+3) Messages", "(1234567) Messages", "(1/3) Messages", "(1.5) Messages", "(1,23) Messages",
            "(1,234.567) Messages", "(-2) Messages", "(١٢) Messages", "(٣) Messages", "(2021) Messages",
            "(1999) Messages",
        ]
        for title in titles {
            #expect(read(title, at: chat, arrived: "Messages") == nil, "\(title)")
        }
        #expect(read("", at: chat, arrived: "") == nil)
        #expect(read("Messages", at: chat, arrived: "Messages") == nil)
        let mailTitles = [
            "Inbox - someone@example.com - Mail", "Inbox (0) - someone@example.com - Mail",
            "Inbox - someone (2) - Mail", "Inbox (3.5) - Mail", "Inbox (three) - Mail", "Inbox (3) extra - Mail",
        ]
        for title in mailTitles {
            #expect(read(title, at: inbox, arrived: "Inbox - Mail") == nil, "\(title)")
        }
    }

    @Test func aYearIsACountOnlyWhenTheTitleSaysMore() {
        // At the front, a four-digit year is taken for a year; grouped or
        // with a plus, it can be nothing but a count.
        #expect(read("(2,021) Feed", at: chat, arrived: "Feed") == Unread(count: 2021))
        #expect(read("(2021+) Feed", at: chat, arrived: "Feed") == Unread(count: 2021, more: true))
        #expect(read("(2100) Feed", at: chat, arrived: "Feed") == Unread(count: 2100))
    }

    @Test func showsItsCount() {
        #expect(Unread(count: 3).text == 3.formatted())
        #expect(Unread(count: 99, more: true).text == "99+")
        #expect(Unread(count: 1234).text == 1234.formatted())
    }
}
