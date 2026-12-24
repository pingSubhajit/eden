import Testing

/// Waits for something WebKit brings, such as a page or an icon it draws,
/// and goes on as soon as it is there. A new web view needs a process of its
/// own, and a busy simulator has taken 14 seconds to start one, before the
/// page had begun to load. A minute leaves room for that; what never comes
/// still fails the test.
@MainActor
func arrival(of what: Comment, sourceLocation: SourceLocation = #_sourceLocation,
             _ arrived: @MainActor () async -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(60)
    while await !arrived() {
        try #require(ContinuousClock.now < deadline, what, sourceLocation: sourceLocation)
        try await Task.sleep(for: .milliseconds(10))
    }
}
