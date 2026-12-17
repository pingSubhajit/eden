import Foundation

/// Why a page didn't arrive, said plainly: the same few kinds on every
/// device, each with one sentence, and the address it was going to, to try
/// again with.
public struct PageFailure: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// No such site: the name didn't lead anywhere.
        case notFound
        /// The site is there but didn't answer, or turned the connection away.
        case unreachable
        /// No connection to the internet at all.
        case offline
        /// The site took too long to answer.
        case timedOut
        /// The connection couldn't be made private: a certificate that isn't
        /// good, or a secure connection that failed.
        case insecure
        /// Anything else, said in the system's own words.
        case other
    }

    public let kind: Kind
    /// Where the page was going: what Try Again goes to, rather than the
    /// page before, which the tab shows the address of again once a load has
    /// failed.
    public let address: URL?
    /// The system's own words, for `other`.
    public let reason: String

    public init(kind: Kind, address: URL?, reason: String = "") {
        self.kind = kind
        self.address = address
        self.reason = reason
    }

    /// From what WebKit said, and the address it was asked for when the
    /// error doesn't say. Nil for a load that was only stopped or replaced,
    /// or handed to a download: not a failure at all.
    public init?(_ error: Error, asked: URL?) {
        let error = error as NSError
        guard !Self.notFailures(error) else { return nil }
        let failing = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        self.init(kind: Self.kind(of: error), address: failing ?? asked, reason: error.localizedDescription)
    }

    /// The sentence that says what happened.
    public var title: String {
        switch kind {
        case .notFound: "This site can't be found."
        case .unreachable: "This site isn't answering."
        case .offline: "You're not connected to the internet."
        case .timedOut: "This site took too long to answer."
        case .insecure: "This connection isn't private."
        case .other: "This page couldn't be opened."
        }
    }

    /// What to do about it, or the system's words when there is nothing
    /// plainer to say.
    public var advice: String {
        switch kind {
        case .notFound: "Check the address."
        case .unreachable: "It may be down for now. Try again in a moment."
        case .offline: "Check Wi-Fi or mobile data, then try again."
        case .timedOut: "It may be busy. Try again in a moment."
        case .insecure: "Eden couldn't make a secure connection to this site."
        case .other: reason
        }
    }

    /// Stopped by hand, replaced by another load, or a response turned into a
    /// download or handed to a plug-in: WebKit calls each a failure.
    private static func notFailures(_ error: NSError) -> Bool {
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return true }
        // WebKitErrorFrameLoadInterruptedByPolicyChange, and
        // WebKitErrorPlugInWillHandleLoad.
        return error.domain == "WebKitErrorDomain" && [102, 204].contains(error.code)
    }

    private static func kind(of error: NSError) -> Kind {
        guard error.domain == NSURLErrorDomain else { return .other }
        switch error.code {
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
            return .notFound
        case NSURLErrorCannotConnectToHost, NSURLErrorBadServerResponse, NSURLErrorZeroByteResource:
            return .unreachable
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorInternationalRoamingOff,
             NSURLErrorDataNotAllowed, NSURLErrorCallIsActive:
            return .offline
        case NSURLErrorTimedOut:
            return .timedOut
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
             NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
             NSURLErrorServerCertificateNotYetValid, NSURLErrorClientCertificateRejected,
             NSURLErrorClientCertificateRequired, NSURLErrorAppTransportSecurityRequiresSecureConnection:
            return .insecure
        default:
            return .other
        }
    }
}
