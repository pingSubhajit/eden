import Foundation

/// One per load of an extension. An automatic restart reuses WebKit's
/// context, so only the history goes to the new load, never its callbacks.
@MainActor
final class ExtensionWorkerRestarts {
    typealias Instant = ContinuousClock.Instant
    typealias Cancel = () -> Void

    struct Clock {
        var now: () -> Instant = { .now }
        var schedule: (Instant, @escaping @MainActor () -> Void) -> Cancel = { deadline, run in
            let task = Task { @MainActor in
                try await Task.sleep(until: deadline, clock: .continuous)
                try Task.checkCancellation()
                run()
            }
            return { task.cancel() }
        }
    }

    struct History {
        fileprivate var attempts = 0
        fileprivate var last: Instant?
    }

    enum Failure: String {
        case failed = "its worker wouldn't start"
        case silent = "its worker stopped answering"
    }

    private static let delays: [Duration] = [.seconds(60), .seconds(120), .seconds(240), .seconds(480)]
    static let limit = delays.count + 1
    private static let healthy = Duration.seconds(600)

    private let clock: Clock
    private let start: (@escaping (Bool) -> Void) -> Void
    private let restart: (Failure, UUID) -> Void
    private let stopped: () -> Void
    private var history: History
    private var generation = 0
    private var active = true
    private var gaveUp = false
    private var pending: Failure?
    /// All pages waiting for the same restart can cancel it. Pages can
    /// outlive a reload, so each new request gets a different token.
    private(set) var probe: String?
    private var retry: Cancel?
    private var preparing: UUID?
    private var checking: UUID?
    private var lastErrorCheck: Instant?
    private var errorCheck: Cancel?
    private var followUps: [Cancel] = []

    init(history: History = History(), clock: Clock = Clock(),
         start: @escaping (@escaping (Bool) -> Void) -> Void,
         restart: @escaping (Failure, UUID) -> Void, stopped: @escaping () -> Void) {
        self.history = history
        self.clock = clock
        self.start = start
        self.restart = restart
        self.stopped = stopped
        // A fresh load can fail without another error notification. Check
        // once after startup and once after it has had time to stay up.
        if history.last != nil {
            for delay in [Duration.seconds(15), Self.healthy + .seconds(5)] {
                followUps.append(clock.schedule(clock.now() + delay) { [weak self] in self?.check() })
            }
        }
    }

    func cancel() {
        active = false
        stopChecking()
    }

    private func stopChecking() {
        clear()
        followUps.forEach { $0() }
        followUps.removeAll()
    }

    private func clear() {
        generation += 1
        pending = nil
        probe = nil
        retry?()
        retry = nil
        preparing = nil
        checking = nil
        errorCheck?()
        errorCheck = nil
    }

    /// WebKit keeps old errors in the list even when a later start worked.
    /// Ask once more before unloading, at most twice a minute.
    func reportedFailure() {
        guard active, !gaveUp, preparing == nil, checking == nil, errorCheck == nil else { return }
        // A second report may describe a new failure. Delay the check
        // instead of dropping the only report of it.
        var at = clock.now() + .seconds(2)
        if let lastErrorCheck { at = max(at, lastErrorCheck + .seconds(30)) }
        errorCheck = clock.schedule(at) { [weak self] in
            guard let self else { return }
            self.errorCheck = nil
            self.lastErrorCheck = self.clock.now()
            self.check()
        }
    }

    /// Some failed starts never call back. Ignore a late answer after the
    /// timeout, including one that arrives during the next attempt.
    private func startOnce(_ finish: @escaping (Bool) -> Void) {
        var finished = false
        let timeout = clock.schedule(clock.now() + .seconds(8)) {
            guard !finished else { return }
            finished = true
            finish(false)
        }
        start { running in
            guard !finished else { return }
            finished = true
            timeout()
            finish(running)
        }
    }

    /// A page can still wake a worker after automatic restarts have stopped.
    /// Only the load that got the request may act on the answer.
    func wake() async {
        let current = generation
        for attempt in 0..<3 {
            guard active, current == generation, !Task.isCancelled else { return }
            let running = await withCheckedContinuation { done in
                startOnce { done.resume(returning: $0) }
            }
            guard active, current == generation, !Task.isCancelled else { return }
            if running { started(); return }
            if attempt < 2 { try? await Task.sleep(for: .milliseconds(400)) }
        }
        request(.failed)
    }

    private func check() {
        guard active, !gaveUp, preparing == nil, checking == nil, pending != .silent else { return }
        let ticket = UUID()
        checking = ticket
        startOnce { [weak self] running in
            guard let self, self.checking == ticket else { return }
            self.checking = nil
            if running { self.started() } else { self.request(.failed) }
        }
    }

    /// A page that heard nothing after waking the worker knows more than
    /// WebKit, which can report success even when no message gets through.
    func answered(_ token: String) {
        guard probe == token else { return }
        pending = nil
        started()
    }

    func started() {
        guard active, !gaveUp, pending != .silent else { return }
        clear()
        if let last = history.last, clock.now() - last >= Self.healthy { history = History() }
    }

    @discardableResult
    func request(_ failure: Failure) -> Bool {
        guard active, !gaveUp else { return false }
        if history.attempts >= Self.limit {
            gaveUp = true
            stopChecking()
            stopped()
            return false
        }
        if failure == .silent, probe == nil { probe = UUID().uuidString }
        if pending == nil || failure == .silent { pending = failure }
        guard preparing == nil else { return false }
        if let last = history.last {
            let earliest = last + Self.delays[history.attempts - 1]
            if clock.now() < earliest {
                if retry == nil {
                    retry = clock.schedule(earliest) { [weak self] in
                        guard let self, let pending = self.pending else { return }
                        self.retry = nil
                        if pending == .silent { self.request(pending) } else { self.check() }
                    }
                }
                return false
            }
        }
        guard let reason = pending else { return false }
        retry?()
        retry = nil
        let ticket = UUID()
        preparing = ticket
        restart(reason, ticket)
        return true
    }

    /// Reading storage.session can suspend. Count only a restart that
    /// still belongs to this load and is still needed after the read.
    func takeRestart(_ ticket: UUID) -> History? {
        guard preparing == ticket else { return nil }
        cancel()
        history.attempts += 1
        history.last = clock.now()
        return history
    }
}
