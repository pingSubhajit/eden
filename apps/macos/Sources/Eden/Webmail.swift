import EdenCore
import AppKit

// Email links, written in a webmail. A mailto: link — clicked in a page,
// from another app once Eden is the Mac's email app, or Eden's own Send
// Feedback — opens that webmail's compose page in a tab instead of the
// Mac's mail app, for whoever chose one in Settings › General › Email links
// open in. Off unless asked for: None keeps the Mac's mail app, as before.

/// The webmail email links open in (Settings › General).
enum Webmail: String, CaseIterable, Identifiable {
    case none, gmail, outlook, fastmail, proton

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Your mail app"
        case .gmail: return "Gmail"
        case .outlook: return "Outlook.com"
        case .fastmail: return "Fastmail"
        case .proton: return "Proton Mail"
        }
    }

    /// The same routes used below, including when a sign-in page
    /// carries the compose address in a return parameter.
    private static let routes = Webmail.allCases.compactMap { $0.compose(exactly: MailDraft())?.absoluteString }

    static func containsDraft(_ url: URL?) -> Bool {
        guard let url else { return false }
        switch url.scheme?.lowercased() {
        case "mailto": return true
        case "https", "http": break
        default: return false
        }
        // An account chooser inserts a user path and may reorder the fields.
        if url.host()?.lowercased() == "mail.google.com", url.path.hasPrefix("/mail/"),
           URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains(
               where: { $0.name == "view" && $0.value == "cm" }) == true { return true }
        let text = url.absoluteString
        if routes.contains(where: { text.contains($0) }) { return true }
        guard text.contains("https%3"), let decoded = text.removingPercentEncoding else { return false }
        return routes.contains { decoded.contains($0) }
    }

    /// The compose page with the draft filled in, or nil for None.
    ///
    /// Gmail, Outlook and Fastmail take each field as its own parameter.
    /// Proton Mail takes a whole mailto: in the fragment, the way its own
    /// handler (`/inbox#mailto=%s`) does, and reads to, cc, bcc, subject and
    /// body out of it. Every value is percent-encoded down to the unreserved
    /// characters, so nothing in one field can start another.
    func compose(_ draft: MailDraft) -> URL? {
        guard self != .none else { return nil }
        let fitted = draft.fitted { compose(exactly: $0) }
        // A recipient list alone can exceed the limit. Never silently
        // split a recipient or hand an oversized draft to another app.
        guard let url = compose(exactly: fitted), url.absoluteString.utf8.count <= MailDraft.maxLength else { return nil }
        return url
    }

    private func compose(exactly draft: MailDraft) -> URL? {
        let to = draft.to.joined(separator: ","), cc = draft.cc.joined(separator: ","), bcc = draft.bcc.joined(separator: ",")
        func query(_ pairs: [(String, String)]) -> String {
            pairs.filter { !$0.1.isEmpty }.map { "\($0.0)=\(MailDraft.encode($0.1))" }.joined(separator: "&")
        }
        switch self {
        case .none:
            return nil
        case .gmail:
            let rest = query([("to", to), ("cc", cc), ("bcc", bcc), ("su", draft.subject), ("body", draft.body)])
            return URL(string: "https://mail.google.com/mail/?view=cm&fs=1" + (rest.isEmpty ? "" : "&" + rest))
        case .outlook:
            let rest = query([("to", to), ("cc", cc), ("bcc", bcc), ("subject", draft.subject), ("body", draft.body)])
            return URL(string: "https://outlook.live.com/mail/0/deeplink/compose" + (rest.isEmpty ? "" : "?" + rest))
        case .fastmail:
            // Fastmail's compose route takes to, cc, bcc, subject and body
            // from its query (the same route its own mailto handler,
            // /mail/compose?mailto=%s, goes through).
            let rest = query([("to", to), ("cc", cc), ("bcc", bcc), ("subject", draft.subject), ("body", draft.body)])
            return URL(string: "https://app.fastmail.com/mail/compose" + (rest.isEmpty ? "" : "?" + rest))
        case .proton:
            return URL(string: "https://mail.proton.me/inbox#mailto=" + MailDraft.encode(draft.mailto))
        }
    }
}

/// A mailto: link read as RFC 6068 has it: addresses before the `?`, comma
/// separated, then `to`, `cc`, `bcc`, `subject` and `body` fields, every part
/// percent-encoded. `+` is a plus (user+tag@example.com), never a space.
/// Other fields (In-Reply-To and the rest) are left out: a webmail's compose
/// page has nowhere to put them.
struct MailDraft: Equatable {
    var to: [String] = []
    var cc: [String] = []
    var bcc: [String] = []
    var subject = ""
    var body = ""

    /// Most of each kept, beyond which a link is no longer a draft someone
    /// wrote by hand but something stuffed: browsers and webmails start
    /// refusing addresses somewhere past 8 KB, Gmail around there.
    static let maxRecipients = 50
    static let maxSubject = 500
    static let maxLength = 8000

    init(to: [String] = [], cc: [String] = [], bcc: [String] = [], subject: String = "", body: String = "") {
        self.to = to; self.cc = cc; self.bcc = bcc; self.subject = subject; self.body = body
    }

    init?(_ url: URL) { self.init(string: url.absoluteString) }

    init?(string: String) {
        guard string.prefix(7).lowercased() == "mailto:" else { return nil }
        var rest = Substring(string.dropFirst(7))
        // A fragment means nothing to a mailto (RFC 6068 §2); a `#` in a
        // field is written %23.
        if let hash = rest.firstIndex(of: "#") { rest = rest[..<hash] }
        let parts = rest.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        to = MailDraft.addresses(parts.first.map(String.init) ?? "")
        var subject: String?, body: String?
        if parts.count > 1 {
            for field in parts[1].split(separator: "&") {
                let pair = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let name = MailDraft.decode(String(pair[0])).lowercased()
                let value = pair.count > 1 ? String(pair[1]) : ""
                switch name {
                case "to": to += MailDraft.addresses(value)
                case "cc": cc += MailDraft.addresses(value)
                case "bcc": bcc += MailDraft.addresses(value)
                // The first of each: a second subject can't be meant.
                case "subject": if subject == nil { subject = MailDraft.decode(value) }
                case "body": if body == nil { body = MailDraft.decode(value) }
                default: break
                }
            }
        }
        to = Array(to.prefix(MailDraft.maxRecipients))
        cc = Array(cc.prefix(MailDraft.maxRecipients))
        bcc = Array(bcc.prefix(MailDraft.maxRecipients))
        // One line: a subject has no line breaks to keep.
        self.subject = String((subject ?? "").replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines).joined(separator: " ").prefix(MailDraft.maxSubject))
        // Line breaks come as CRLF (%0D%0A); a webmail's text box wants \n.
        self.body = (body ?? "").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// The draft as a clean mailto: again, every value encoded (for Proton
    /// Mail, and for handing on).
    var mailto: String {
        var fields: [String] = []
        if !cc.isEmpty { fields.append("cc=" + MailDraft.encode(cc.joined(separator: ","), keeping: "@,+")) }
        if !bcc.isEmpty { fields.append("bcc=" + MailDraft.encode(bcc.joined(separator: ","), keeping: "@,+")) }
        if !subject.isEmpty { fields.append("subject=" + MailDraft.encode(subject)) }
        if !body.isEmpty { fields.append("body=" + MailDraft.encode(body.replacingOccurrences(of: "\n", with: "\r\n"))) }
        return "mailto:" + MailDraft.encode(to.joined(separator: ","), keeping: "@,+")
            + (fields.isEmpty ? "" : "?" + fields.joined(separator: "&"))
    }

    /// The draft with its body shortened, if it must be, until `build`
    /// makes an address no longer than maxLength. Never cut inside a
    /// character, and the rest of the draft as it was.
    func fitted(_ build: (MailDraft) -> URL?) -> MailDraft {
        func fits(_ draft: MailDraft) -> Bool {
            guard let url = build(draft) else { return false }
            return url.absoluteString.utf8.count <= MailDraft.maxLength
        }
        if body.utf8.count <= MailDraft.maxLength, fits(self) { return self }
        var low = 0, high = body.prefix(MailDraft.maxLength).count, best = self
        best.body = ""
        guard fits(best) else { return best }
        while low <= high {
            let mid = (low + high) / 2
            var trial = self
            trial.body = String(body.prefix(mid))
            if fits(trial) { best = trial; low = mid + 1 } else { high = mid - 1 }
        }
        return best
    }

    // MARK: - encoding

    private static func addresses(_ text: String) -> [String] {
        decode(text).split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            // An address has no line breaks or control characters in it.
            .filter { !$0.isEmpty && $0.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) } }
    }

    /// %XX decoded, UTF-8; text that isn't valid percent-encoding is kept
    /// as it came rather than lost.
    static func decode(_ text: String) -> String { text.removingPercentEncoding ?? text }

    /// Everything but the unreserved characters (RFC 3986) percent-encoded:
    /// `&`, `=`, `#`, `+`, `?`, `%` and spaces included, so a value can't
    /// end its parameter or start another.
    static func encode(_ text: String, keeping extra: String = "") -> String {
        var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        allowed.insert(charactersIn: extra)
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}

/// Where an email link goes: the webmail chosen, or the Mac's mail app.
@MainActor
enum Mail {
    /// The compose pages opened, and the links handed to another app, on a
    /// test run (Bench's probe says them; Tests/webmail.py).
    static var seen: [String] = []

    static var webmail: Webmail { Shared.prefs.webmail }

    /// The webmail's compose page for `url`, or nil when none is chosen or
    /// it isn't a mailto: link.
    static func compose(for url: URL) -> URL? {
        guard url.scheme?.lowercased() == "mailto", let draft = MailDraft(url) else { return nil }
        return webmail.compose(draft)
    }

    /// A mailto: Eden was handed by macOS with no webmail chosen — it was
    /// made the Mac's email app, and then None picked. It goes to the next
    /// app that takes email links, never back to Eden (any copy of it): the
    /// Mac's own default when that isn't Eden, else Mail, else the first.
    static func handToSystem(_ url: URL) {
        guard let app = otherMailApp(for: url) else {
            if Store.testing { seen.append("system: none") }
            return
        }
        if Store.testing {
            seen.append("system: " + name(of: app))
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// A second installation can also claim mailto. Never send the
    /// message back to any copy of Eden, even one at another path.
    static func isEden(_ app: URL, id: String?) -> Bool {
        if app.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL { return true }
        guard let id = id?.lowercased() else { return false }
        return id == Bundle.main.bundleIdentifier?.lowercased()
            || id == "com.subhajit.eden" || id.hasPrefix("com.subhajit.eden.")
    }

    static func otherMailApp(for url: URL) -> URL? {
        let workspace = NSWorkspace.shared
        if let first = workspace.urlForApplication(toOpen: url), !isEden(first, id: AppSites.id(of: first)) {
            return first
        }
        let others = workspace.urlsForApplications(toOpen: url).filter { !isEden($0, id: AppSites.id(of: $0)) }
        return others.first { AppSites.id(of: $0) == "com.apple.mail" } ?? others.first
    }

    // MARK: - being the email app

    private static var handler: URL? {
        guard let probe = URL(string: "mailto:someone@example.com") else { return nil }
        return NSWorkspace.shared.urlForApplication(toOpen: probe)
    }

    static var handlerName: String? { handler.map(name(of:)) }

    static var isDefault: Bool {
        handler?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
    }

    /// Asks macOS to send mailto: here. Only from the button in Settings:
    /// macOS asks the person to confirm, and the answer comes through
    /// `done`, on the main thread. Never from a test run.
    static func becomeDefault(_ done: @escaping @MainActor (Bool) -> Void) {
        guard !Store.testing, webmail != .none else { done(false); return }
        NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: "mailto") { error in
            DispatchQueue.main.async { MainActor.assumeIsolated { done(error == nil) } }
        }
    }

    private static func name(of app: URL) -> String {
        FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
    }
}

extension Browser {
    /// Keep the source tab's private store. A draft can include the entire
    /// address of the page it was written on.
    @discardableResult
    func openCompose(_ compose: URL, beside source: Tab) -> Tab {
        if Store.testing { Mail.seen.append("page: " + compose.absoluteString) }
        return open(compose, foreground: true, from: source, link: true)
    }
}
