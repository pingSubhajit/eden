import XCTest
@testable import EdenCore

/// Why a page didn't arrive, said plainly (PageFailure).
final class PageFailureTests: XCTestCase {
    private let asked = URL(string: "https://example.com/a")!

    private func failure(_ code: Int, domain: String = NSURLErrorDomain, failing: URL? = nil) -> PageFailure? {
        let info: [String: Any] = failing.map { [NSURLErrorFailingURLErrorKey: $0] } ?? [:]
        return PageFailure(NSError(domain: domain, code: code, userInfo: info), asked: asked)
    }

    func testEachKindOfTroubleIsSaidItsOwnWay() {
        XCTAssertEqual(failure(NSURLErrorCannotFindHost)?.kind, .notFound)
        XCTAssertEqual(failure(NSURLErrorDNSLookupFailed)?.kind, .notFound)
        XCTAssertEqual(failure(NSURLErrorCannotConnectToHost)?.kind, .unreachable)
        XCTAssertEqual(failure(NSURLErrorNotConnectedToInternet)?.kind, .offline)
        XCTAssertEqual(failure(NSURLErrorNetworkConnectionLost)?.kind, .offline)
        XCTAssertEqual(failure(NSURLErrorDataNotAllowed)?.kind, .offline)
        XCTAssertEqual(failure(NSURLErrorTimedOut)?.kind, .timedOut)
        XCTAssertEqual(failure(NSURLErrorServerCertificateUntrusted)?.kind, .insecure)
        XCTAssertEqual(failure(NSURLErrorSecureConnectionFailed)?.kind, .insecure)
        XCTAssertEqual(failure(NSURLErrorBadURL)?.kind, .other)
        XCTAssertEqual(failure(101, domain: "WebKitErrorDomain")?.kind, .other)
    }

    func testAStoppedOrReplacedLoadIsNoFailure() {
        XCTAssertNil(failure(NSURLErrorCancelled))
        XCTAssertNil(failure(102, domain: "WebKitErrorDomain"))
        XCTAssertNil(failure(204, domain: "WebKitErrorDomain"))
    }

    func testTryAgainGoesWhereThePageWasGoing() {
        let failing = URL(string: "https://nowhere.invalid/")!
        XCTAssertEqual(failure(NSURLErrorCannotFindHost, failing: failing)?.address, failing)
        XCTAssertEqual(failure(NSURLErrorCannotFindHost)?.address, asked)
    }

    func testEveryKindHasASentenceAndAdvice() {
        for kind in [PageFailure.Kind.notFound, .unreachable, .offline, .timedOut, .insecure] {
            let said = PageFailure(kind: kind, address: asked)
            XCTAssertTrue(said.title.hasSuffix("."), "\(kind)")
            XCTAssertFalse(said.advice.isEmpty, "\(kind)")
        }
        XCTAssertEqual(PageFailure(kind: .other, address: nil, reason: "Something odd").advice, "Something odd")
    }
}
