import AppKit
import Network
import WebKit
import XCTest
@testable import Eden

/// A pin put down or put to sleep while its page is still loading stops
/// saying it loads: its row's spinner went on for good, since the view's own
/// "done" went unheard once it was torn down. A local address that takes the
/// request and never answers keeps the page loading. Nothing is shown.
@MainActor
final class PinLoadingCloseTests: XCTestCase {
    private var listener: NWListener?
    private var held: [NWConnection] = []

    override class func setUp() {
        setenv("EDEN_PROBE", "pin-loading-close-\(getpid())", 1)
        super.setUp()
    }

    override func tearDown() {
        listener?.cancel()
        listener = nil
        for connection in held { connection.cancel() }
        held = []
    }

    /// An address that takes a connection and says nothing.
    private func silent() async throws -> URL {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .main)
            MainActor.assumeIsolated { self?.held.append(connection) }
        }
        listener.start(queue: .main)
        for _ in 0..<50 where listener.port == nil { try await Task.sleep(for: .milliseconds(20)) }
        let port = try XCTUnwrap(listener.port?.rawValue)
        return try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/slow"))
    }

    private func loadingPin() async throws -> Tab {
        _ = NSApplication.shared
        let url = try await silent()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(configuration: configuration)
        tab.pin = "P"
        tab.go(to: url)
        for _ in 0..<100 where !tab.loading { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(tab.loading, "the page is loading")
        return tab
    }

    func testAPinPutDownMidLoadStopsLoading() async throws {
        let tab = try await loadingPin()
        defer { tab.close() }
        tab.rest()
        XCTAssertFalse(tab.loading, "put down: not loading")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(tab.loading)
    }

    func testAPinPutToSleepMidLoadStopsLoading() async throws {
        let tab = try await loadingPin()
        defer { tab.close() }
        tab.sleep(picture: nil)
        XCTAssertFalse(tab.loading, "asleep: not loading")
    }
}
