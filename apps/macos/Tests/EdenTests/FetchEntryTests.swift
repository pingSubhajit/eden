import AppKit
import Combine
import Foundation
import WebKit
import XCTest
@testable import Eden

@MainActor
final class FetchEntryTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    func testCopyAddressOffersOnlyWhatAnotherAppCanFetch() {
        func address(_ text: String) -> String? { Keep.address(of: URL(string: text)) }

        // A signed link only works exactly as it was asked.
        let signed = "https://cdn.example.test/a%20b.zip?x-amz-signature=a%2Fb+c&y=1#part"
        XCTAssertEqual(address(signed), signed)
        XCTAssertEqual(address("http://example.test/a.zip"), "http://example.test/a.zip")
        XCTAssertEqual(address("https://me:made-up@example.test/a.zip"), "https://example.test/a.zip")

        XCTAssertNil(address("blob:https://example.test/1234"))
        XCTAssertNil(address("data:text/plain,hello"))
        XCTAssertNil(address("file:///tmp/a.zip"))
        XCTAssertNil(Keep.address(of: nil))
        XCTAssertNil(FetchEntry(name: "a.zip", request: nil, webView: nil).address)
    }

    func testAListWrittenBeforeAddressesStillReads() throws {
        let written = #"[{"name":"a.zip","from":"example.test","path":"/tmp/a.zip","date":0}]"#
        let list = try JSONDecoder().decode([Keep].self, from: Data(written.utf8))
        XCTAssertEqual(list.first?.name, "a.zip")
        XCTAssertNil(list.first?.address)
    }

    func testAnAddressSurvivesTheListsFile() throws {
        let keep = Keep(name: "a.zip", from: "example.test", path: "/tmp/a.zip", date: Date(timeIntervalSince1970: 0),
                        address: "https://example.test/a.zip")
        let read = try JSONDecoder().decode(Keep.self, from: JSONEncoder().encode(keep))
        XCTAssertEqual(read, keep)
    }

    func testFailedResumeDataAllowsResumeWithoutOriginalRequest() async throws {
        let webView = makeWebView()
        let entry = FetchEntry(name: "archive.zip", request: nil, webView: webView)
        entry.failed(NSError(domain: "DownloadFixture", code: 1), resumeData: Data([1, 2, 3]))

        XCTAssertEqual(entry.state, .failed)
        XCTAssertTrue(entry.canResume)
        XCTAssertFalse(entry.canRetry)
        XCTAssertEqual(try XCTUnwrap(Fetches().beginResume(entry)?.resumeData), Data([1, 2, 3]))
    }

    func testPauseWithoutResumeDataBecomesRetryableWithVisibleReason() async throws {
        let webView = makeWebView()
        let request = URLRequest(url: URL(string: "https://example.test/archive.zip")!)
        let entry = FetchEntry(name: "archive.zip", request: request, webView: webView)

        entry.stopped(.pause, data: nil)

        XCTAssertEqual(entry.state, .failed)
        XCTAssertFalse(entry.canResume)
        XCTAssertTrue(entry.canRetry)
        XCTAssertTrue(try XCTUnwrap(entry.errorDescription).contains("doesn't let this download pause"))
    }

    func testACancelInFlightRedrawsTheRow() {
        let entry = FetchEntry(name: "archive.zip", request: nil, webView: nil)
        _ = entry.preparingToStop(.pause)
        XCTAssertEqual(entry.stopping, "Pausing…")
        var redraws = 0
        let watching = entry.objectWillChange.sink { redraws += 1 }

        // What upgradeStopToCancel does when Cancel is pressed mid-pause.
        entry.pendingStop = .cancel

        XCTAssertEqual(redraws, 1)
        XCTAssertEqual(entry.stopping, "Cancelling…")
        watching.cancel()
    }

    func testCancelSaysCancellingWhileItStops() {
        let entry = FetchEntry(name: "archive.zip", request: nil, webView: nil)
        _ = entry.preparingToStop(.cancel)
        XCTAssertEqual(entry.state, .pausing)
        XCTAssertEqual(entry.stopping, "Cancelling…")
    }

    func testBeginResumeRejectsDuplicateActionWhileWebKitStarts() async throws {
        let webView = makeWebView()
        let entry = FetchEntry(name: "archive.zip", request: nil, webView: webView)
        entry.failed(NSError(domain: "DownloadFixture", code: 1), resumeData: Data([1]))
        let fetches = Fetches()

        let first = try XCTUnwrap(fetches.beginResume(entry))

        XCTAssertTrue(fetches.accepts(first))
        XCTAssertNil(fetches.beginResume(entry))
    }

    func testRemovingPendingStartInvalidatesItsCallback() async throws {
        let webView = makeWebView()
        let request = URLRequest(url: URL(string: "https://example.test/archive.zip")!)
        let entry = FetchEntry(name: "archive.zip", request: request, webView: webView)
        entry.failed(NSError(domain: "DownloadFixture", code: 1), resumeData: nil)
        let fetches = Fetches()
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("retry.zip")
        let start = try XCTUnwrap(fetches.beginRetry(entry, destination: { target }))

        XCTAssertTrue(fetches.accepts(start))
        fetches.removeStarting(entry)

        XCTAssertFalse(fetches.accepts(start))
        XCTAssertNil(entry.request)
        XCTAssertNil(entry.webView)
    }

    func testAFileThatCannotBeCreatedOffersRetryNotResume() throws {
        let request = URLRequest(url: try XCTUnwrap(URL(string: "https://example.test/archive.zip")))
        let entry = FetchEntry(name: "archive.zip", request: request, webView: makeWebView())
        entry.failed(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotCreateFile), resumeData: Data([1, 2, 3]))

        XCTAssertEqual(entry.state, .failed)
        XCTAssertFalse(entry.canResume)
        XCTAssertTrue(entry.canRetry)
    }

    func testADownloadThatStopsMovingSaysStalledUntilBytesComeAgain() async throws {
        let entry = FetchEntry(name: "archive.zip", request: nil, webView: makeWebView())
        entry.stallAfter = 0.05
        let progress = Progress(totalUnitCount: 100)
        progress.completedUnitCount = 10
        entry.record(progress, trackFile: false)
        XCTAssertFalse(entry.stalled)

        try await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(entry.stalled)

        progress.completedUnitCount = 20
        entry.record(progress, trackFile: false)
        XCTAssertFalse(entry.stalled)
    }

    /// A download that never sends a byte says Stalled too.
    func testADownloadThatNeverSendsAByteSaysStalled() async throws {
        let entry = FetchEntry(name: "archive.zip", request: nil, webView: makeWebView())
        entry.stallAfter = 0.05
        entry.watchForStall()
        XCTAssertFalse(entry.stalled)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(entry.stalled)
    }

    func testAStalledDownloadThatFailsIsNoLongerStalled() async throws {
        let entry = FetchEntry(name: "archive.zip", request: nil, webView: makeWebView())
        entry.stallAfter = 0.05
        let progress = Progress(totalUnitCount: 100)
        progress.completedUnitCount = 10
        entry.record(progress, trackFile: false)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(entry.stalled)
        entry.failed(NSError(domain: "DownloadFixture", code: 1), resumeData: nil)
        XCTAssertFalse(entry.stalled)

        try await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(entry.stalled)
    }

    /// A refusal is the folder's, as WebKit says it or as the file system
    /// does underneath; a server's error is not.
    func testAFolderRefusalIsKnownByItsErrors() {
        XCTAssertTrue(FetchEntry.refusedByFolder(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotCreateFile)))
        let beneath = NSError(domain: NSURLErrorDomain, code: NSURLErrorUnknown,
                              userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))])
        XCTAssertTrue(FetchEntry.refusedByFolder(beneath))
        XCTAssertTrue(FetchEntry.refusedByFolder(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)))
        XCTAssertFalse(FetchEntry.refusedByFolder(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)))
        XCTAssertFalse(FetchEntry.refusedByFolder(NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse)))
    }

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        return WKWebView(frame: .zero, configuration: configuration)
    }
}
