import Foundation

/// How many unread a page says it has, read from its title: what a tab's
/// hover card shows beside its site, so a mailbox or a chat out of sight
/// can be glanced at without going there.
///
/// Pages say it in one of two ways. Chats and social sites put a bracketed
/// count at the very front, "(3) Messages", which is only believed once the
/// page has put it there, in front of the title it came with: one that came
/// as "Messages" and now says "(3) Messages" is counting, but one that came
/// with a number there, "(1) Chapter", may be numbered for anything, and
/// going on to "(2) Chapter" says nothing more.
/// Webmail puts it after the
/// mailbox's name, "Inbox (12) - someone@example.com - Mail", which is only
/// believed after an inbox's own name, on the webmail sites known to write
/// it so. Anywhere else a bracketed number further along is as likely to be
/// a year, an episode or a version ("Film (2021) - Reviews").
///
/// On webmail the title is as often an open message's subject, which can
/// be anything, "(2) Trip" or "Inbox (2)" alike, so there either way is
/// believed only on the inbox itself, by its address, never on a message
/// open in it or another folder. A number that may be something else is
/// left alone: a count not shown is better than a wrong one.
public struct Unread: Equatable, Sendable {
    /// How many, more than none.
    public let count: Int
    /// The page said there are more than that, "(99+)".
    public let more: Bool

    public init(count: Int, more: Bool = false) {
        self.count = count
        self.more = more
    }

    /// The count as it is shown, grouped as numbers are here: "3", "1,234",
    /// "99+".
    public var text: String { count.formatted() + (more ? "+" : "") }

    /// Webmail that writes its unread count after the mailbox's name.
    static let mailHosts: Set<String> = [
        "mail.google.com", "outlook.live.com", "outlook.office.com", "outlook.office365.com", "mail.proton.me",
        "app.fastmail.com", "mail.yahoo.com", "mail.zoho.com", "app.hey.com",
    ]

    /// An inbox's name, in the languages webmail is most read in, lowercased:
    /// the one mailbox whose name no message's subject is likely to be.
    static let inboxes: Set<String> = [
        "inbox", "posteingang", "boîte de réception", "bandeja de entrada", "caixa de entrada", "posta in arrivo",
        "postvak in", "inkorgen", "indbakke", "innboks", "saapuneet", "odebrane", "doručená pošta", "přijaté",
        "входящие", "вхідні", "gelen kutusu", "受信トレイ", "收件箱", "收件匣", "받은편지함",
    ]

    /// What separates a title's parts: the mailbox, the account, the site.
    private static let separators = [" - ", " – ", " — ", " | "]

    /// The count `title` says, on the page at `address`; nil for none.
    /// `arrived`: the title the page named itself with as it came, for a
    /// count at the front to be believed.
    public static func read(title: String, arrived: String, address: URL?) -> Unread? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let arrived = arrived.trimmingCharacters(in: .whitespacesAndNewlines)
        var front: Unread?
        if counted(arrived) == nil, let (count, rest) = counted(title), rest == Substring(arrived) {
            front = count
        }
        guard let address, let host = address.host()?.lowercased(), mailHosts.contains(host) else { return front }
        guard showsInbox(address) else { return nil }
        if let front { return front }
        // The mailbox's own part, before the account and the site's name:
        // an inbox's name, then its count, "Inbox (12)".
        var first = Substring(title)
        for separator in separators {
            if let range = first.range(of: separator) { first = first[..<range.lowerBound] }
        }
        first = first.drop { $0.isWhitespace }
        guard first.hasSuffix(")"), let open = first.lastIndex(of: "("),
              inboxes.contains(first[..<open].trimmingCharacters(in: .whitespaces).lowercased())
        else { return nil }
        return number(first[first.index(after: open)..<first.index(before: first.endIndex)], front: false)
    }

    /// A count at the very front of `title`, and the rest of it after.
    private static func counted(_ title: String) -> (count: Unread, rest: Substring)? {
        guard title.hasPrefix("("), let close = title.firstIndex(of: ")"),
              let count = number(title[title.index(after: title.startIndex)..<close], front: true)
        else { return nil }
        return (count, title[title.index(after: close)...].drop { $0.isWhitespace })
    }

    /// Whether a webmail address is its inbox, rather than a message open in
    /// it or another folder: its last step is "inbox", in the fragment where
    /// a page keeps its place that way ("#inbox", a message "#inbox/…"),
    /// or else in its path ("/u/0/inbox").
    static func showsInbox(_ address: URL) -> Bool {
        let fragment = address.fragment(percentEncoded: false) ?? ""
        let place = fragment.isEmpty ? address.path(percentEncoded: false) : fragment
        let steps = place.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first?
            .split(separator: "/") ?? []
        return steps.last?.lowercased() == "inbox"
    }

    /// The count inside a pair of brackets: "3", "12+", "1,234", "3 unread".
    /// `front`: at the title's very front, where a year in brackets is more
    /// likely a year than that many unread.
    private static func number(_ inside: Substring, front: Bool) -> Unread? {
        var text = inside.trimmingCharacters(in: .whitespaces)
        if text.lowercased().hasSuffix(" unread") {
            text = String(text.dropLast(" unread".count)).trimmingCharacters(in: .whitespaces)
        }
        let more = text.hasSuffix("+")
        if more { text.removeLast() }
        guard let digits = digits(text), digits.first != "0", let count = Int(digits), count > 0 else { return nil }
        if front, !more, digits.count == text.count, (1900...2099).contains(count) { return nil }
        return Unread(count: count, more: more)
    }

    /// The digits of a whole number written with ASCII digits only, plain
    /// ("1234") or grouped in threes by one mark ("1,234", "1.234",
    /// "1 234"); nil for anything else, such as "1.5" or "2/3". Up to six
    /// digits: more is no count a page writes.
    private static func digits(_ text: String) -> String? {
        let isDigit: (Character) -> Bool = { $0.isASCII && $0.isNumber }
        guard let mark = text.first(where: { !isDigit($0) }) else {
            return (1...6).contains(text.count) ? text : nil
        }
        guard [",", ".", " ", "\u{00A0}", "\u{202F}"].contains(mark) else { return nil }
        let groups = text.split(separator: mark, omittingEmptySubsequences: false)
        guard let lead = groups.first, (1...3).contains(lead.count),
              groups.dropFirst().allSatisfy({ $0.count == 3 }),
              groups.allSatisfy({ $0.allSatisfy(isDigit) })
        else { return nil }
        let joined = groups.joined()
        return joined.count <= 6 ? joined : nil
    }
}
