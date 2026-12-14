import CryptoKit
import Foundation
import Security

/// A certificate the Mac doesn't trust, as one site showed it: what
/// Continue Anyway lets through, and all it lets through. Another bad
/// certificate on the same name is a different excuse and is asked about
/// again, so a network that swaps in its own after you said yes to the
/// site's gets the question, not the page.
struct CertificateExcuse: Hashable {
    let host: String
    /// The SHA-256 of the leaf certificate's DER encoding.
    let leaf: Data

    /// Nil when the trust holds no certificate to tell it apart by.
    init?(host: String, trust: SecTrust) {
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let first = chain.first else {
            return nil
        }
        self.host = host
        self.leaf = Data(SHA256.hash(data: SecCertificateCopyData(first) as Data))
    }
}

/// One question per bad certificate at a time. A page opens several
/// connections to its own site at once, and each one that meets a
/// certificate the Mac doesn't trust asks. Each asked for itself, so
/// "can't prove who it is" came back right after Go Back or Continue Anyway,
/// once for every connection still waiting. Now the first one asks; the
/// others wait on its answer. Continue Anyway is then kept for the launch
/// (Dialogs.excused), and a Go Back given a moment ago is the answer for
/// those that come just after it.
///
/// Waiting is per tab: a page only ever waits on a question asked over its
/// own tab. One held for a tab behind (see Browser.ask) never leaves the
/// page in front loading with nothing to answer.
///
/// Continue Anyway is only ever the answer for the exact certificate shown
/// (see CertificateExcuse). Go Back is the answer for the whole site for a
/// moment: refusing more never lets anything through.
@MainActor
final class TrustAnswers {
    static let shared = TrustAnswers()

    /// How long an answer stands for the connections that come after it.
    static let lingers: TimeInterval = 5

    /// A question waited on: the tab it is over, and the certificate.
    private struct Question: Hashable {
        let tab: UUID
        let excuse: CertificateExcuse
    }

    private var waiting: [Question: [(Bool) -> Void]] = [:]
    /// When each site was last refused.
    private var refused: [String: Date] = [:]

    /// Whether the caller should ask. If not, `then` has its answer: now,
    /// from a Go Back just given, or later, when the question up already is
    /// answered.
    func join(_ excuse: CertificateExcuse, tab: UUID, now: Date = Date(), then: @escaping (Bool) -> Void) -> Bool {
        if let at = refused[excuse.host], now.timeIntervalSince(at) < Self.lingers {
            then(false)
            return false
        }
        let question = Question(tab: tab, excuse: excuse)
        if waiting[question] != nil {
            waiting[question]?.append(then)
            return false
        }
        waiting[question] = [then]
        return true
    }

    /// The question for `excuse` over `tab` was answered: everyone waiting
    /// on it has the answer. A no answers the site's other certificates
    /// waiting in that tab too.
    func answer(_ excuse: CertificateExcuse, tab: UUID, ok: Bool, now: Date = Date()) {
        var handlers = waiting.removeValue(forKey: Question(tab: tab, excuse: excuse)) ?? []
        if !ok {
            // Refusals older than they stand go, so the list doesn't grow
            // for as long as Eden runs.
            refused = refused.filter { now.timeIntervalSince($0.value) < Self.lingers }
            refused[excuse.host] = now
            for question in Array(waiting.keys) where question.tab == tab && question.excuse.host == excuse.host {
                handlers += waiting.removeValue(forKey: question) ?? []
            }
        }
        handlers.forEach { $0(ok) }
    }
}
