import XCTest
@testable import Eden

@MainActor
extension Tab {
    /// Until the first page of a tab just made has started loading: until
    /// its view has an address at all, so not for a tab that already had a
    /// page. The first pages after launch wait for the blocker's list, a
    /// second at most (Shield.whenReady), and a test run is a launch: a test
    /// that loads a page of its own straight into `web` waits for this
    /// first, or the tab's page lands on top of the test's once the list is
    /// ready.
    func untilStarted(file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<250 where web.url == nil { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertNotNil(web.url, "the tab's own page has started", file: file, line: line)
    }
}
