import XCTest
@testable import Eden

@MainActor
final class ExtensionWorkerRestartsTests: XCTestCase {
    private typealias Worker = ExtensionWorkerRestarts

    /// Run the same timers as the app. WebKit can answer now, late or never.
    @MainActor
    private final class Fixture {
        let origin = Worker.Instant.now
        lazy var now = origin
        var checks: [(Bool) -> Void] = []
        var reply: Bool?
        var tickets: [UUID] = []
        var starts: [Duration] = []
        var stops = 0
        var timers: [UUID: (at: Worker.Instant, run: @MainActor () -> Void)] = [:]

        func load(_ history: Worker.History = .init()) -> Worker {
            let clock = Worker.Clock(now: { self.now }, schedule: { at, run in
                let id = UUID()
                self.timers[id] = (at, run)
                return { self.timers[id] = nil }
            })
            return Worker(history: history, clock: clock, start: { finish in
                self.checks.append(finish)
                if let reply = self.reply { finish(reply) }
            }, restart: { _, ticket in
                self.starts.append(self.now - self.origin)
                self.tickets.append(ticket)
            }, stopped: { self.stops += 1 })
        }

        func restarted(_ old: Worker) throws -> Worker {
            let ticket = try XCTUnwrap(tickets.last)
            return load(try XCTUnwrap(old.takeRestart(ticket)))
        }

        func advance(to seconds: Int) {
            let end = origin + .seconds(seconds)
            while let (id, timer) = timers.min(by: { $0.value.at < $1.value.at }), timer.at <= end {
                timers[id] = nil
                now = timer.at
                timer.run()
            }
            now = end
        }
    }

    func testOneRetryInsideMinuteChecksBeforeReloading() throws {
        let f = Fixture()
        let first = f.load()
        XCTAssertTrue(first.request(.failed))
        let next = try f.restarted(first)
        f.advance(to: 10)
        for _ in 0..<30 { XCTAssertFalse(next.request(.failed)) }
        f.advance(to: 15)
        try XCTUnwrap(f.checks.last)(false)
        f.advance(to: 59)
        XCTAssertEqual(f.checks.count, 1)
        XCTAssertEqual(f.starts, [.zero])
        f.advance(to: 60)
        XCTAssertEqual(f.checks.count, 2)
        try XCTUnwrap(f.checks.last)(false)
        XCTAssertEqual(f.starts, [.zero, .seconds(60)])
        XCTAssertFalse(next.request(.failed), "the session read is still in flight")
    }

    func testFollowUpsBackOffAndStopOnceUntilReloadEvenAfterLateSuccess() throws {
        let f = Fixture()
        var worker = f.load()
        XCTAssertTrue(worker.request(.failed))
        for (start, next) in [(0, 60), (60, 180), (180, 420), (420, 900)] {
            worker = try f.restarted(worker)
            f.advance(to: start + 15)
            try XCTUnwrap(f.checks.last)(false)
            f.advance(to: next)
            try XCTUnwrap(f.checks.last)(false)
        }
        XCTAssertEqual(f.starts, [0, 60, 180, 420, 900].map { .seconds($0) })
        worker = try f.restarted(worker)
        f.advance(to: 915)
        try XCTUnwrap(f.checks.last)(false)
        XCTAssertTrue(f.timers.isEmpty)
        f.advance(to: 86400)
        worker.started()
        XCTAssertFalse(worker.request(.silent))
        XCTAssertEqual(f.starts.count, Worker.limit)
        XCTAssertEqual(f.stops, 1)
        XCTAssertTrue(f.load().request(.failed))
    }

    func testSuccessfulCheckCancelsRetryButShortLivedStartsStillCount() throws {
        let f = Fixture()
        let first = f.load()
        first.request(.failed)
        let next = try f.restarted(first)
        next.request(.failed)
        f.advance(to: 15)
        try XCTUnwrap(f.checks.last)(true)
        f.advance(to: 60)
        XCTAssertEqual(f.checks.count, 1)
        XCTAssertTrue(next.request(.failed))
        let third = try f.restarted(next)
        f.advance(to: 75)
        try XCTUnwrap(f.checks.last)(true)
        XCTAssertFalse(third.request(.silent))
        f.advance(to: 179)
        XCTAssertEqual(f.starts.count, 2)
        f.advance(to: 180)
        XCTAssertEqual(f.starts.count, 3)
    }

    func testHealthyFollowUpResetsBackoff() throws {
        let f = Fixture()
        let first = f.load()
        first.request(.failed)
        let next = try f.restarted(first)
        for at in [15, 605] {
            f.advance(to: at)
            try XCTUnwrap(f.checks.last)(true)
        }
        XCTAssertTrue(next.request(.failed))
        let third = try f.restarted(next)
        XCTAssertFalse(third.request(.silent))
        f.advance(to: 665)
        XCTAssertEqual(f.starts, [.zero, .seconds(605), .seconds(665)])
    }

    func testSilentWorkerNeedsARealReplyAndDoesNotLoseItsPlace() throws {
        let f = Fixture()
        let first = f.load()
        first.request(.failed)
        let next = try f.restarted(first)
        next.request(.failed)
        XCTAssertFalse(next.request(.silent))
        next.started()
        f.advance(to: 59)
        XCTAssertTrue(f.checks.isEmpty)
        f.advance(to: 60)
        XCTAssertEqual(f.starts.count, 2)
        let third = try f.restarted(next)
        XCTAssertFalse(third.request(.silent))
        let token = try XCTUnwrap(third.probe)
        third.answered(token)
        XCTAssertNil(third.probe)
        f.advance(to: 75)
        try XCTUnwrap(f.checks.last)(true)
        f.advance(to: 180)
        XCTAssertEqual(f.starts.count, 2)
    }

    func testNewFailureAfterSuccessfulCheckWaitsForTheRateLimit() throws {
        let f = Fixture()
        let worker = f.load()
        worker.reportedFailure()
        f.advance(to: 2)
        try XCTUnwrap(f.checks.last)(true)
        f.advance(to: 10)
        for _ in 0..<10 { worker.reportedFailure() }
        f.advance(to: 31)
        XCTAssertEqual(f.checks.count, 1)
        f.advance(to: 32)
        XCTAssertEqual(f.checks.count, 2)
        try XCTUnwrap(f.checks.last)(false)
        XCTAssertEqual(f.starts, [.seconds(32)])
    }

    func testReportedErrorsAreCheckedOnceAndLateCallbacksCannotRevive() throws {
        let f = Fixture()
        let worker = f.load()
        for _ in 0..<10 { worker.reportedFailure() }
        f.advance(to: 1)
        XCTAssertTrue(f.checks.isEmpty)
        f.advance(to: 2)
        XCTAssertEqual(f.checks.count, 1)
        let late = try XCTUnwrap(f.checks.first)
        f.advance(to: 10)
        let ticket = try XCTUnwrap(f.tickets.first)
        late(true)
        XCTAssertNotNil(worker.takeRestart(ticket), "a timed out probe cannot cancel a later restart")
        late(false)
        XCTAssertEqual(f.starts.count, 1)
    }

    func testSuccessDuringProbeOrSessionReadInvalidatesOnlyOldWork() throws {
        let f = Fixture()
        let worker = f.load()
        worker.reportedFailure()
        f.advance(to: 2)
        worker.started()
        try XCTUnwrap(f.checks.first)(false)
        worker.reportedFailure()
        f.advance(to: 29)
        XCTAssertEqual(f.checks.count, 1)
        XCTAssertTrue(f.starts.isEmpty)
        XCTAssertTrue(worker.request(.failed))
        let ticket = try XCTUnwrap(f.tickets.first)
        worker.started()
        XCTAssertTrue(worker.request(.failed))
        XCTAssertNil(worker.takeRestart(ticket))
        XCTAssertNotNil(worker.takeRestart(try XCTUnwrap(f.tickets.last)))
    }

    func testUnloadCancelsTimersAndInFlightChecksOnlyForTheirOwner() throws {
        let f = Fixture()
        let first = f.load()
        first.request(.failed)
        let old = try f.restarted(first)
        old.request(.failed)
        f.advance(to: 15)
        let late = try XCTUnwrap(f.checks.last)
        old.cancel()
        let replacement = f.load()
        XCTAssertTrue(replacement.request(.failed))
        let current = try f.restarted(replacement)
        current.request(.silent)
        late(true)
        late(false)
        XCTAssertFalse(old.request(.silent))
        f.advance(to: 75)
        XCTAssertEqual(f.starts, [.zero, .seconds(15), .seconds(75)])
        current.cancel()
        f.advance(to: 1000)
        XCTAssertEqual(f.checks.count, 1)
        XCTAssertTrue(f.timers.isEmpty)
    }

    func testEitherPageCanCancelTheSameRetryButNotItsReplacement() throws {
        let f = Fixture()
        let first = f.load()
        first.request(.silent)
        let next = try f.restarted(first)
        XCTAssertFalse(next.request(.silent))
        let fromA = try XCTUnwrap(next.probe)
        XCTAssertFalse(next.request(.silent))
        let fromB = try XCTUnwrap(next.probe)
        XCTAssertEqual(fromA, fromB)
        next.answered(fromA)
        XCTAssertNil(next.probe)
        XCTAssertFalse(next.request(.silent))
        let fresh = try XCTUnwrap(next.probe)
        next.answered(fromB)
        XCTAssertEqual(next.probe, fresh)
        f.advance(to: 60)
        XCTAssertEqual(f.starts.count, 2)
    }

    func testOldPageReplyCannotCancelAnotherLoadsRequest() throws {
        let f = Fixture()
        let first = f.load()
        XCTAssertTrue(first.request(.silent))
        let token = try XCTUnwrap(first.probe)
        let next = try f.restarted(first)
        XCTAssertFalse(next.request(.silent))
        XCTAssertNotEqual(next.probe, token)
        next.answered(token)
        f.advance(to: 60)
        XCTAssertEqual(f.starts.count, 2)
    }

    func testWakeSuccessCancelsAPendingFailedStart() async throws {
        let f = Fixture()
        let first = f.load()
        first.request(.failed)
        let next = try f.restarted(first)
        f.advance(to: 15)
        try XCTUnwrap(f.checks.last)(false)
        f.reply = true
        await next.wake()
        f.advance(to: 60)
        XCTAssertEqual(f.checks.count, 2)
        XCTAssertEqual(f.starts.count, 1)
    }
}
