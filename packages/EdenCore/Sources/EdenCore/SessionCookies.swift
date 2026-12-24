import CryptoKit
import Foundation
import os
import Security
import WebKit

// A site's cookies without an expiry, its session's: a sign-in made without
// "keep me signed in", a cart, a payment on its way, a player's settings.
// WebKit keeps them in memory alone, in its network process, so every quit,
// update or crash took them and signed you out of what they held. Eden keeps
// them while it brings your tabs back: each store's, written a moment after
// they change, sealed with a key that never leaves this device's keychain,
// and put back in its store before the first page of a run loads
// (whenRestored). Never a private tab's: its store is never kept here.
// Never synced: a session is this device's.
//
// Put back only where the store holds nothing newer (missing), and put back
// again, the same way, when WebKit's network process has started over
// without them. Never kept: a partitioned cookie, which can't be put back in
// its partition.

@MainActor
public final class SessionCookies: NSObject {
    public static let shared = SessionCookies(folder: Store.file("Session cookies"), key: sealingKey)

    /// The keychain's key; a test run's world seals with one of its own,
    /// never touching the keychain of the person running it.
    nonisolated private static func sealingKey() -> SymmetricKey? {
        Store.testing ? SymmetricKey(data: Data(repeating: 7, count: 32)) : Keychain.key()
    }

    /// Where the sealed files go, one a store.
    private let folder: URL
    /// The key they are sealed with; nil if the keychain won't give one,
    /// and then nothing is kept or put back.
    private let key: @Sendable () -> SymmetricKey?
    /// The network process a store's cookies live in now (networkProcess);
    /// a test's own, to start one over.
    private let networkProcess: @MainActor (WKWebsiteDataStore) -> Int32
    /// Where every write and removal of a file happens, one after another in
    /// the order asked: never on the main actor, where a keychain or a disk
    /// that stalls would stall the app, and the quit's own time limit with it.
    private let disk = DispatchQueue(label: "Eden session cookies", qos: .utility)
    /// How much has been asked of `disk` and isn't done yet, counted from
    /// the moment it is asked: a quit or a move to the background waits.
    private let onDisk = OSAllocatedUnfairLock(initialState: 0)

    /// A store kept here: its file, whether its cookies are back, what waits
    /// on them, and its writes. `generation` moves on whenever what was kept
    /// stops counting (its site data cleared, the store forgotten): a restore
    /// or a write begun before stops at its next step rather than putting
    /// back, or writing down, what was just taken.
    private final class Kept {
        let store: WKWebsiteDataStore
        let name: String
        var restored = false
        /// Its file couldn't be opened while the device's protected data
        /// was closed: read again once it opens (protectedData).
        var locked = false
        var waiting: [() -> Void] = []
        var generation = 0
        /// A write waiting for the cookies to settle.
        var settling: Task<Void, Never>?
        /// The last write in line, and how many are still to finish.
        var writing: Task<Void, Never>?
        var writes = 0
        /// What its file holds, as far as this run knows; nil when it
        /// doesn't, and the next look writes whatever it finds. A jar that
        /// reads the same writes nothing.
        var written: [Saved]?
        /// The network process its cookies were last seen in; 0 until one
        /// is seen.
        var network: Int32 = 0
        /// How many times its cookies began to be put back again: a read of
        /// the jar begun before one is of the jar the process emptied, and
        /// is never written, however late it comes back.
        var restores = 0
        /// Its site data cleared, and its file not yet known to be gone:
        /// nothing in it is put back, even after a network process started
        /// over, until a write takes its place.
        var clearing = false
        /// One site's data being cleared (clearing(_:matching:_:)): its
        /// jar is not written meanwhile, since a read of it before WebKit
        /// is done would put the site's cookies back in the file. The
        /// clears waiting their turn behind it, in the order asked.
        var siteClearing = false
        var sitesWaiting: [() -> Void] = []
        /// The sites cleared, by a cookie's domain, whose cookies the file
        /// may still hold: never put back, by a restore begun at any point
        /// of a clear or after a file update that failed, until a write
        /// that leaves them out reaches the disk.
        var unkept: [(String) -> Bool] = []
        /// Writes that failed in a row, and the one try waiting after them
        /// (Backoff).
        var failures = 0
        var retrying: Task<Void, Never>?

        init(store: WKWebsiteDataStore, name: String) {
            self.store = store
            self.name = name
        }
    }

    /// By name: one store under it, however many times WebKit hands it out.
    private var kept: [String: Kept] = [:]

    /// Whether the device's protected files and keychain are open: closed on
    /// an iPhone started and not yet unlocked, where Eden may be launched in
    /// the background. A restore that can't read them then waits, its pages
    /// with it, rather than letting them load signed out. On iOS not known
    /// until the app says (protectedData), and waited on until then; a Mac's
    /// are open whenever Eden runs.
    private var protectedOpen: Bool? = {
        #if os(iOS)
        nil
        #else
        true
        #endif
    }()

    /// The stores read again every few seconds while they are in use, and
    /// the one loop that reads them.
    private var polls = Polls()
    private var polling: Task<Void, Never>?

    var retryDelay: (Int) -> Duration = Backoff.delay(after:)

    /// How long after a change its store is written: long enough for a page
    /// setting a dozen at once to be one write.
    private static let settle: Duration = .milliseconds(500)

    public init(
        folder: URL,
        key: @escaping @Sendable () -> SymmetricKey?,
        networkProcess: @escaping @MainActor (WKWebsiteDataStore) -> Int32 = SessionCookies.networkProcess(of:)
    ) {
        self.folder = folder
        self.key = key
        self.networkProcess = networkProcess
    }

    // MARK: - keeping a store

    /// `store`'s session cookies kept from now on, under its name: its
    /// identifier, or "default" for WebKit's own store (`name` for a test's
    /// store, which has neither). `restoring`: the ones kept last run put
    /// back in it, as the tabs are; a fresh start forgets them instead.
    /// Pages wait for them (whenRestored). A private tab's store, kept
    /// nowhere, is never kept here either.
    public func keep(_ store: WKWebsiteDataStore, as name: String? = nil, restoring: Bool) {
        guard let name = name ?? Self.name(of: store), kept[name] == nil else { return }
        let one = Kept(store: store, name: name)
        kept[name] = one
        store.httpCookieStore.add(self)
        guard restoring else {
            remove(file(name))
            return done(one)
        }
        restore(one)
    }

    /// The device's protected data opened or closed, as the iPhone app hears
    /// it. Opened, what waited for it is read now.
    public func protectedData(open: Bool) {
        protectedOpen = open
        guard open else { return }
        for one in kept.values where one.locked {
            one.locked = false
            restore(one)
        }
    }

    /// `one`'s cookies from its file, put back. Nothing kept, nothing to
    /// wait for: pages load as they always did. Otherwise read and opened on
    /// the disk's queue, never here, where a keychain that is slow to answer
    /// would hold up the launch. A file that won't open with the device's
    /// protected data closed waits for it; any other that won't is let go,
    /// so pages never wait on what can't come.
    private func restore(_ one: Kept, again: Bool = false, tries: Int = 0) {
        let source = file(one.name)
        // A cleared store's file, still there, holds what was cleared.
        guard !one.clearing, FileManager.default.fileExists(atPath: source.path) else {
            if !one.clearing { one.written = [] }
            restarted(one)
            return done(one)
        }
        let generation = one.generation
        Task {
            let reading = await onDisk { [key] in Self.read(source, key: key) }
            guard one.generation == generation else { return }
            guard case .cookies(let saved) = reading else {
                if protectedOpen != true { one.locked = true }
                // Opened while it was being read: once more.
                else if !again { restore(one, again: true) }
                else { done(one) }
                return
            }
            // None from a file that wouldn't open: whatever the jar holds is
            // written over it at the next look.
            one.written = saved.isEmpty ? nil : saved
            // Only those the store holds nothing newer of, read now, after
            // the file: one already there was set this run, or kept by
            // WebKit with an expiry, since this file was written.
            let jar = one.store.httpCookieStore
            let present = await jar.allCookies()
            guard one.generation == generation else { return }
            // The process they go into, noted before they do: one that ends
            // while they are being set takes them with it, and they are put
            // back again in the next, a few times at most.
            restarted(one)
            let back = saved.filter { cookie in !one.unkept.contains { $0(cookie.domain) } }
            await Self.set(Self.missing(back.compactMap(\.cookie), from: present), in: jar)
            guard one.generation == generation else { return }
            if restarted(one), tries < Self.restoreTries {
                one.restores += 1
                return restore(one, tries: tries + 1)
            }
            done(one)
        }
    }

    /// How many times in a row cookies are put back into a network process
    /// that ended while they went in, before pages are let go without them.
    private static let restoreTries = 3

    /// `cookies` set in `jar` all at once, returning once every one is in:
    /// one round trip to the network process, not one a cookie.
    private static func set(_ cookies: [HTTPCookie], in jar: WKHTTPCookieStore) async {
        guard !cookies.isEmpty else { return }
        await withCheckedContinuation { (finished: CheckedContinuation<Void, Never>) in
            var left = cookies.count
            for cookie in cookies {
                jar.setCookie(cookie) {
                    left -= 1
                    if left == 0 { finished.resume() }
                }
            }
        }
    }

    /// `go` once `store`'s session cookies are back: at once for a store not
    /// kept here, a private tab's, or one already back. Where a page is
    /// loaded, so the first one of a run is signed in as it was, and one
    /// loaded after WebKit's network process started over is too.
    public func whenRestored(_ store: WKWebsiteDataStore, _ go: @escaping () -> Void) {
        guard let one = kept(store) else { return go() }
        if one.restored, restarted(one) { restoreAgain(one) }
        guard !one.restored else { return go() }
        one.waiting.append(go)
    }

    /// The one kept for `store`: the same object, or the same store handed
    /// out again (by its identifier; WebKit's own store as "default").
    private func kept(_ store: WKWebsiteDataStore) -> Kept? {
        kept.values.first { $0.store === store } ?? Self.name(of: store).flatMap { kept[$0] }
    }

    private static func name(of store: WKWebsiteDataStore) -> String? {
        guard store.isPersistent else { return nil }
        return store.identifier?.uuidString ?? "default"
    }

    private func done(_ one: Kept) {
        guard !one.restored else { return }
        one.restored = true
        let waiting = one.waiting
        one.waiting = []
        waiting.forEach { $0() }
    }

    // MARK: - WebKit's network process started over

    /// The pid of the network process `store`'s cookies live in, 0 while
    /// none runs or where WebKit doesn't say. The Mac's alone: WebKit tells
    /// it through a method of its own, which an iPhone app doesn't call.
    nonisolated public static func networkProcess(of store: WKWebsiteDataStore) -> Int32 {
        #if os(macOS)
        let ask = NSSelectorFromString("_networkProcessIdentifier")
        guard store.responds(to: ask) else { return 0 }
        typealias Get = @convention(c) (AnyObject, Selector) -> Int32
        return unsafeBitCast(store.method(for: ask), to: Get.self)(store, ask)
        #else
        return 0
        #endif
    }

    /// Whether `one`'s cookies now live in another network process than the
    /// one last seen, none running counting as another; the one now noted.
    /// The process ended (a crash, or the system taking it back for its
    /// memory) and its session cookies went with it.
    @discardableResult
    private func restarted(_ one: Kept) -> Bool {
        let now = networkProcess(one.store)
        let before = one.network
        if now != 0 { one.network = now }
        return before != 0 && now != before
    }

    /// The store's jar emptied of its sessions with the network process:
    /// what its file holds put back as at launch, pages waiting for it,
    /// and nothing written meanwhile, which would write the emptied jar
    /// over the file being read.
    private func restoreAgain(_ one: Kept) {
        guard one.restored else { return }
        one.restored = false
        one.restores += 1
        one.settling?.cancel()
        one.settling = nil
        restore(one)
    }

    // MARK: - while a store is used

    /// A response came into `store` (a page committed, a redirect): it may
    /// have set cookies, and the page's own scripts may be about to.
    public func active(_ store: WKWebsiteDataStore) {
        guard let one = kept(store) else { return }
        arm([one.name])
    }

    /// A page finished loading into `store`: written a moment from now, and
    /// read every few seconds after that. WebKit tells a store made by
    /// identifier nothing of a change in its cookies.
    public func loaded(_ store: WKWebsiteDataStore) {
        guard let one = kept(store) else { return }
        changed(one)
        arm([one.name])
    }

    /// A click, a key or a scroll in the app: a single-page app signs in
    /// with no page load after it, and a site renews its sign-in as it is
    /// used. Every store is read every few seconds for a minute. A scroll
    /// counts once a second at most.
    public func used(scrolling: Bool = false) {
        if scrolling, !polls.scrolls() { return }
        arm(Array(kept.keys))
    }

    private func arm(_ names: [String]) {
        let now = Date()
        for name in names { polls.arm(name, at: now) }
        poll()
    }

    /// One loop for every store, while any is armed; gone when none is.
    /// A store whose write is waiting to be tried again is left to that try.
    private func poll() {
        guard polling == nil, !polls.idle else { return }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Polls.every)
                guard let self, !Task.isCancelled else { return }
                let due = self.polls.due()
                guard !due.isEmpty else {
                    self.polling = nil
                    return
                }
                for name in due {
                    guard let one = self.kept[name], one.retrying == nil else { continue }
                    self.write(one)
                }
            }
        }
    }

    // MARK: - forgetting

    /// A store's session cookies gone from the disk at once, as its site
    /// data goes (Clear Website Data), and kept again from the next one. A
    /// restore still under way stops, and what waited on it goes ahead:
    /// there is nothing to put back. Said again once the site data is gone,
    /// for a read of the jar begun in between.
    public func cleared(_ store: WKWebsiteDataStore) {
        guard let one = kept(store) else { return }
        stop(one)
        one.clearing = true
        // Not known to be gone until it is: the emptied jar isn't taken for
        // what the file holds, and a removal that failed is tried again, by
        // a write of the jar as it is by then, emptied with the site data.
        // Asked of the disk now, in its turn after any write already
        // asked, and looked for once it is done.
        one.written = nil
        let source = file(one.name)
        remove(source)
        let generation = one.generation
        Task {
            let gone = await onDisk { !FileManager.default.fileExists(atPath: source.path) }
            guard one.generation == generation else { return }
            if gone { one.clearing = false } else { retry(one) }
        }
        done(one)
    }

    /// One site's data cleared from `store`: `clear` takes it from WebKit,
    /// and the site's session cookies leave the store's file before it
    /// does, so a quit or a crash meanwhile can't bring its sign-in back at
    /// the next launch. `matches` says by a cookie's domain whether it is
    /// the site's; the other sites' cookies stay kept. From the start none
    /// of the site's is put back, by the restore at launch or one after
    /// WebKit's network process starts over, until a write without them
    /// is on the disk; the jar is written once WebKit is done. One store's
    /// clears go one at a time: two at once each filtered the file as it
    /// stood before the other, and the later put back what the earlier had
    /// taken out. False when the file couldn't be read or written: the
    /// site's sign-in may come back at the next launch.
    @discardableResult
    public func clearing(_ store: WKWebsiteDataStore, matching matches: @escaping (String) -> Bool,
                         _ clear: () async -> Void) async -> Bool {
        guard let one = kept(store) else {
            await clear()
            return true
        }
        one.unkept.append(matches)
        while kept(store) === one, !one.restored || one.siteClearing {
            await withCheckedContinuation { (turn: CheckedContinuation<Void, Never>) in
                if one.restored { one.sitesWaiting.append { turn.resume() } } else { one.waiting.append { turn.resume() } }
            }
        }
        guard kept(store) === one else {
            await clear()
            return true
        }
        one.siteClearing = true
        // A write that has read the jar already, the site's cookies in it,
        // is dropped rather than written after the file below. One past
        // that point has its file queued on the disk already, and the
        // file is read after it, as it is, never as this run last knew it.
        stop(one)
        let generation = one.generation
        var kept = true
        if !one.clearing {
            let reading = await onDisk { [key, source = file(one.name)] () -> Reading? in
                FileManager.default.fileExists(atPath: source.path) ? Self.read(source, key: key) : nil
            }
            if one.generation == generation {
                switch reading {
                case .cookies(let saved):
                    let rest = saved.filter { !matches($0.domain) }
                    if rest != saved { kept = await save(rest, as: one.name) }
                    if one.generation == generation { one.written = kept ? rest : nil }
                case .shut:
                    kept = false
                    one.written = nil
                case nil:
                    one.written = []
                }
            }
        }
        await clear()
        one.siteClearing = false
        if self.kept(store) === one { write(one) }
        if !one.sitesWaiting.isEmpty { one.sitesWaiting.removeFirst()() }
        return kept
    }

    /// A store no longer kept, and its file gone: its space or profile
    /// deleted.
    public func forget(_ store: WKWebsiteDataStore) {
        guard let one = kept(store) else { return }
        forget(named: one.name)
    }

    /// The same, by name: for a store this run never opened, its file.
    public func forget(named name: String) {
        if let one = kept.removeValue(forKey: name) {
            stop(one)
            one.store.httpCookieStore.remove(self)
            done(one)
            // Clears waiting their turn go now, each finding its store
            // forgotten: one would otherwise wait on a turn never passed.
            let waiting = one.sitesWaiting
            one.sitesWaiting = []
            waiting.forEach { $0() }
        }
        polls.disarm(name)
        remove(file(name))
    }

    /// Whatever was under way for `one` counts no more.
    private func stop(_ one: Kept) {
        one.generation += 1
        one.locked = false
        one.settling?.cancel()
        one.settling = nil
        one.retrying?.cancel()
        one.retrying = nil
        one.failures = 0
    }

    // MARK: - writing

    /// Whether a change is still to be written, or a file still to be
    /// written or removed.
    public var unwritten: Bool {
        onDisk.withLock { $0 > 0 }
            || kept.values.contains { $0.settling != nil || $0.writing != nil || $0.retrying != nil }
    }

    /// Every store read once more and written if it changed, and every write
    /// under way on the disk: going to the background, where the app may not
    /// come back, and quitting. Read, not only what WebKit announced: it
    /// tells nobody of a cookie a page's fetch set in a store made by
    /// identifier.
    public func flush() async {
        let all = Array(kept.values)
        for one in all {
            one.settling?.cancel()
            one.settling = nil
            write(one)
        }
        for one in all { await one.writing?.value }
        await onDisk {}
    }

    private func changed(_ cookies: WKHTTPCookieStore) {
        guard let one = kept.values.first(where: { $0.store.httpCookieStore === cookies }) else { return }
        changed(one)
    }

    /// A write a moment from now, once the store's cookies have settled.
    /// A retry will read them afresh, unless a flush is already under
    /// way and may have read the jar before this change.
    private func changed(_ one: Kept) {
        guard one.restored, one.retrying == nil || one.writing != nil else { return }
        one.settling?.cancel()
        one.settling = Task { [weak self] in
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled, let self else { return }
            one.settling = nil
            self.write(one)
        }
    }

    /// A write of `one` as its cookies are now, after any already under way,
    /// so the last to finish is the latest. Dropped if what is kept for it
    /// stopped counting while its cookies were being read, or if they are
    /// being put back meanwhile; a jar its network process emptied is put
    /// back instead, never written. Only what reached the disk counts as
    /// written: a write that failed is tried again, later each time
    /// (Backoff).
    private func write(_ one: Kept) {
        let generation = one.generation
        let before = one.writing
        one.writes += 1
        one.writing = Task { [weak self] in
            // A flush awaiting this task must see it finished, even if it
            // was dropped. Only the last write can clear the queue.
            defer {
                one.writes -= 1
                if one.writes == 0 { one.writing = nil }
            }
            await before?.value
            let restores = one.restores
            let all = await one.store.httpCookieStore.allCookies()
            guard let self, one.generation == generation, one.restored, one.restores == restores,
                  !one.siteClearing else { return }
            if self.restarted(one) { return self.restoreAgain(one) }
            let session = Self.keeping(all)
            if session != one.written {
                let wrote = await self.save(session, as: one.name)
                guard one.generation == generation else { return }
                guard wrote else { return self.retry(one) }
                one.written = session
                one.clearing = false
            }
            // A previous write may have failed after this one was queued.
            // Retire its retry only once the file matches the jar.
            one.unkept = []
            one.failures = 0
            one.retrying?.cancel()
            one.retrying = nil
        }
    }

    /// One more read and write of `one` once its writes have failed for a
    /// while, replacing any try already waiting.
    private func retry(_ one: Kept) {
        // The retry reads the jar afresh. A change reported during the
        // failed write mustn't race it and defeat the backoff.
        one.settling?.cancel()
        one.settling = nil
        one.failures += 1
        let delay = retryDelay(one.failures)
        one.retrying?.cancel()
        one.retrying = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            one.retrying = nil
            self.write(one)
        }
    }

    /// Sealed and written on the disk's queue, after anything asked of it
    /// before; a store cleared since asks for its removal after this, so
    /// what was cleared stays gone. True once the file holds `session`, or
    /// holds nothing and is gone: a file that stayed would put back at the
    /// next launch what was signed out of.
    private func save(_ session: [Saved], as name: String) async -> Bool {
        let destination = file(name)
        guard !session.isEmpty else { return await removed(destination) }
        guard let plain = try? JSONEncoder().encode(session) else { return false }
        return await onDisk { [folder, key] in
            guard let key = key(), let sealed = try? AES.GCM.seal(plain, using: key).combined else { return false }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            #if os(iOS)
            let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            #else
            let options: Data.WritingOptions = .atomic
            #endif
            return (try? sealed.write(to: destination, options: options)) != nil
        }
    }

    /// `file` removed on the disk's queue, in its turn: whether it is gone.
    private func removed(_ file: URL) async -> Bool {
        await onDisk {
            do {
                try FileManager.default.removeItem(at: file)
                return true
            } catch {
                return !FileManager.default.fileExists(atPath: file.path)
            }
        }
    }

    private func remove(_ file: URL) {
        enqueue { try? FileManager.default.removeItem(at: file) }
    }

    /// `work` on the disk's queue, queued now, after everything asked of it
    /// before, and counted in `onDisk` until it is done.
    private func enqueue(_ work: @escaping @Sendable () -> Void) {
        let counted = onDisk
        counted.withLock { $0 += 1 }
        disk.async {
            work()
            counted.withLock { $0 -= 1 }
        }
    }

    /// The same, awaited, with what it gives: no longer counted by the time
    /// whoever waits on it goes on.
    private func onDisk<Result: Sendable>(_ work: @escaping @Sendable () -> Result) async -> Result {
        let counted = onDisk
        counted.withLock { $0 += 1 }
        return await withCheckedContinuation { (finished: CheckedContinuation<Result, Never>) in
            disk.async {
                let result = work()
                counted.withLock { $0 -= 1 }
                finished.resume(returning: result)
            }
        }
    }

    /// A file read: its cookies, none if it doesn't open with the key (the
    /// key it was sealed with gone), or shut, its file or the key not to be
    /// had for now.
    private enum Reading: Sendable {
        case cookies([Saved])
        case shut
    }

    nonisolated private static func read(_ source: URL, key: @Sendable () -> SymmetricKey?) -> Reading {
        guard let sealed = try? Data(contentsOf: source), let key = key() else { return .shut }
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key),
              let saved = try? JSONDecoder().decode([Saved].self, from: plain)
        else { return .cookies([]) }
        return .cookies(saved)
    }

    private func file(_ name: String) -> URL {
        folder.appendingPathComponent(name + ".sealed")
    }
}

extension SessionCookies: WKHTTPCookieStoreObserver {
    nonisolated public func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        MainActor.assumeIsolated { changed(cookieStore) }
    }
}

// MARK: - which cookies

extension SessionCookies {
    /// What is kept of a store's cookies: its session ones, those that can
    /// be made again as they were, in an order of their own, so a jar that
    /// hasn't changed reads the same.
    static func keeping(_ all: [HTTPCookie]) -> [Saved] {
        all.compactMap(Saved.init).sorted { ($0.domain, $0.path, $0.name) < ($1.domain, $1.path, $1.name) }
    }

    /// Of `back`, what to put back in a jar that holds `present`: only the
    /// cookies it holds nothing of the same name for that a page would be
    /// sent with them. One already there is newer than the file; put back
    /// beside it, the older value went out too, and a site that renews its
    /// sign-in as it is used took that for a stale session and signed you
    /// out. So not only the same name, domain and path: `.example.com` and
    /// `example.com`, `www.example.com` under `.example.com`, and `/app`
    /// under `/` are the same cookie to the site.
    static func missing(_ back: [HTTPCookie], from present: [HTTPCookie]) -> [HTTPCookie] {
        let there = Dictionary(grouping: present, by: \.name)
        return back.filter { cookie in
            !(there[cookie.name] ?? []).contains { sentTogether($0, cookie) }
        }
    }

    /// Whether a page could be sent both: their domains, the leading dot
    /// and case aside, one the other or under it, and their paths one the
    /// other or under it. Wider than WebKit's own matching (a cookie for a
    /// host alone isn't sent to a host under it), on purpose: one not put
    /// back is the store as it would be without the file, one put back
    /// wrongly a stale sign-in.
    static func sentTogether(_ a: HTTPCookie, _ b: HTTPCookie) -> Bool {
        func host(_ cookie: HTTPCookie) -> String {
            let domain = cookie.domain.lowercased()
            return domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        }
        func folder(_ cookie: HTTPCookie) -> String {
            cookie.path.hasSuffix("/") ? cookie.path : cookie.path + "/"
        }
        let (first, second) = (host(a), host(b))
        let domains = first == second || first.hasSuffix("." + second) || second.hasSuffix("." + first)
        let (one, other) = (folder(a), folder(b))
        return domains && (one.hasPrefix(other) || other.hasPrefix(one))
    }
}

// MARK: - a cookie, written down

extension SessionCookies {
    /// What a session cookie is made again from. No expiry: it is one.
    struct Saved: Codable, Equatable {
        let name: String
        let value: String
        let domain: String
        let path: String
        let secure: Bool
        let httpOnly: Bool
        let sameSite: String?

        /// A session cookie worth keeping, or nil: one with an expiry is
        /// WebKit's own to keep, and a partitioned one (a site in a frame of
        /// another) can't be set back in its partition: put back without
        /// it, it would follow that frame to every site.
        init?(_ cookie: HTTPCookie) {
            guard cookie.isSessionOnly, !cookie.name.isEmpty,
                  cookie.properties?[HTTPCookiePropertyKey("StoragePartition")] == nil,
                  cookie.properties?[HTTPCookiePropertyKey("Partitioned")] == nil
            else { return nil }
            name = cookie.name
            value = cookie.value
            domain = cookie.domain
            path = cookie.path
            secure = cookie.isSecure
            httpOnly = cookie.isHTTPOnly
            sameSite = cookie.sameSitePolicy?.rawValue
        }

        var cookie: HTTPCookie? {
            var properties: [HTTPCookiePropertyKey: Any] = [
                .name: name, .value: value, .domain: domain, .path: path,
            ]
            if secure { properties[.secure] = "TRUE" }
            if httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            if let sameSite { properties[.sameSitePolicy] = sameSite }
            return HTTPCookie(properties: properties)
        }
    }
}

// MARK: - when to look again

extension SessionCookies {
    /// The stores to read again without being told, and until when: a
    /// minute after the last sign they are in use (a page, a redirect, a
    /// click, a key, a scroll), every few seconds. Left alone, nothing is
    /// read, and no process is woken for it.
    struct Polls: Equatable {
        static let window: TimeInterval = 60
        static let every: Duration = .seconds(5)
        /// A scroll is a stream of events, a hundred a second: it counts
        /// once a second at most. A feed scrolled for minutes fetches all
        /// along, and what those fetches set is read meanwhile.
        static let scrollEvery: TimeInterval = 1

        private(set) var until: [String: Date] = [:]
        private(set) var scrolled: Date?

        /// Read for a minute from `now`, or longer if it already was.
        mutating func arm(_ name: String, at now: Date = Date()) {
            until[name] = max(until[name] ?? .distantPast, now.addingTimeInterval(Self.window))
        }

        mutating func disarm(_ name: String) {
            until[name] = nil
        }

        /// The stores to read now, those whose minute is up let go.
        mutating func due(at now: Date = Date()) -> [String] {
            until = until.filter { $0.value > now }
            return until.keys.sorted()
        }

        var idle: Bool { until.isEmpty }

        /// Whether a scroll at `now` counts: the first, one a second after
        /// the last that did, or one after the clock went back.
        mutating func scrolls(at now: Date = Date()) -> Bool {
            if let scrolled, now >= scrolled, now.timeIntervalSince(scrolled) < Self.scrollEvery { return false }
            scrolled = now
            return true
        }
    }

    /// How long a store waits before its write is tried again, after
    /// `failures` in a row (a full disk): five seconds, twice as long each
    /// time after that, five minutes at most. A disk that stays full isn't
    /// written to every few seconds for as long as Eden runs; a write that
    /// works, or the store's site data cleared, starts over.
    enum Backoff {
        static let first: TimeInterval = 5
        static let most: TimeInterval = 300

        static func delay(after failures: Int) -> Duration {
            guard failures > 0 else { return .zero }
            let doubled = first * pow(2, Double(min(failures - 1, 16)))
            return .seconds(min(doubled, most))
        }
    }
}

// MARK: - the key

extension SessionCookies {
    /// The key the files are sealed with: made once, kept in this device's
    /// keychain, never synced, readable once the device has been unlocked
    /// after starting. On the Mac too, the data protection keychain, never
    /// the login keychain's file, which asks for its password while it is
    /// locked. Fetched, or made, once a run, one call at a time, so two
    /// asking together can't make two keys. A Mac build signed without the
    /// profile that lets it use this keychain keeps no sessions, and says
    /// so in the log.
    enum Keychain {
        private static let service = "Eden session cookies"
        private static let found = OSAllocatedUnfairLock<SymmetricKey?>(initialState: nil)
        private static let log = Logger(subsystem: "com.subhajit.eden.beta", category: "SessionCookies")

        static func key() -> SymmetricKey? {
            found.withLock { known in
                if let known { return known }
                known = fetchOrMake()
                return known
            }
        }

        private static func fetchOrMake() -> SymmetricKey? {
            var item = query()
            item[kSecReturnData] = true
            item[kSecMatchLimit] = kSecMatchLimitOne
            var data: CFTypeRef?
            let read = SecItemCopyMatching(item as CFDictionary, &data)
            if read == errSecSuccess, let data = data as? Data { return SymmetricKey(data: data) }
            guard read == errSecItemNotFound else { return refused(read) }
            let made = SymmetricKey(size: .bits256)
            var new = query()
            new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            new[kSecAttrSynchronizable] = false
            new[kSecValueData] = made.withUnsafeBytes { Data($0) }
            let added = SecItemAdd(new as CFDictionary, nil)
            return added == errSecSuccess ? made : refused(added)
        }

        private static func refused(_ status: OSStatus) -> SymmetricKey? {
            log.error("No key for session cookies (\(status, privacy: .public)): sites' sessions won't outlast a quit")
            return nil
        }

        private static func query() -> [CFString: Any] {
            [
                kSecUseDataProtectionKeychain: true,
                kSecClass: kSecClassGenericPassword,
                kSecAttrService: service,
                kSecAttrAccount: "key",
            ]
        }
    }
}
