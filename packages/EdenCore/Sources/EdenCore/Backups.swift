import Foundation

extension Store {
    /// A failed decode shouldn't turn the next save into an empty list.
    /// Try the newest copy that reads, keeping the bad bytes for inspection.
    /// A missing file may be intentional, so only opt in where removing the
    /// last item writes an empty list rather than deleting the file.
    /// Record the loss before the backup becomes a readable primary.
    /// onRestore runs under the rename lock and must not call Disk.
    public static func readRecovering<Value>(_ file: URL, ifMissing: Bool = false,
                                             onRestore: () -> Void = {},
                                             decode: (Data) -> Value?) -> Value? {
        if let data = try? Data(contentsOf: file) {
            if let value = decode(data) { return value }
        } else if !ifMissing {
            return nil
        }
        return Disk.withFiles {
            // A queued write may have replaced the file since the failed
            // read. Neither move aside a good file nor rename a directory.
            if FileManager.default.fileExists(atPath: file.path) {
                guard Backups.isFile(file), let data = try? Data(contentsOf: file) else { return nil }
                if let value = decode(data) { return value }
                quarantine(file)
            }
            guard Backups.belongs(file) else { return nil }
            for copy in Backups.copies(of: file.lastPathComponent) {
                guard Backups.isFile(copy), let data = try? Data(contentsOf: copy),
                      let value = decode(data) else { continue }
                onRestore()
                try? data.write(to: file, options: .atomic)
                return value
            }
            return nil
        }
    }
}

/// Copies of the files that hold the shape of the browser, kept beside
/// them. A separate copy, never a hard link: a file damaged in place would
/// otherwise spoil its backup with it.
///
///   - Backups/latest/<name>: what was last written to it, the same bytes.
///   - Backups/<yyyy-MM-dd>/<name>: the file as it was before the first
///     time it was replaced that day; the last 14 such days are kept. A
///     loss written over many times since still has yesterday's.
///   - Backups/shrunk/<stem>.<stamp>.json: the file as it was before being
///     replaced by one under a quarter of its size, a full row by an empty
///     one; the last 30 are kept.
///   - Backups/removed/<stem>.<stamp>.json: a space's session file when
///     sync deleted the space (another device's list); the last 30 kept.
///   - Backups/deleted/<stem>.<stamp>.json: the same for a space you
///     deleted yourself, kept 7 days in case it was a slip.
public enum Backups {
    /// Even a sound backup can predate the last sync. A missing item in
    /// that copy must not read as a deletion on every device. Each file
    /// holds all profiles, but each takes in what it agreed separately,
    /// sometimes after another launch.
    public enum Recovery: String {
        case spaces, pins, folders

        private var key: String { "sync.recovered." + rawValue }

        public func record(in store: UserDefaults = Store.settings) {
            store.set(UUID().uuidString, forKey: key)
        }

        public func pending(_ profile: UUID, in store: UserDefaults = Store.settings) -> Bool {
            guard let copy = store.string(forKey: key) else { return false }
            return store.string(forKey: key + "." + profile.uuidString) != copy
        }

        /// Only after this profile's merged files are safely on disk.
        public func finish(_ profile: UUID, in store: UserDefaults = Store.settings) {
            guard let copy = store.string(forKey: key) else { return }
            store.set(copy, forKey: key + "." + profile.uuidString)
        }
    }

    private static let shared: Set<String> = [
        "spaces.json", "pins.json", "pin-folders.json", "kept-groups.json", "windows.json", "profiles.json"
    ]

    /// No other files, especially cookies, history, private data or keys.
    public static func keeps(_ name: String) -> Bool {
        if shared.contains(name) { return true }
        for stem in ["session", "tabs"] {
            if name == "\(stem).json" { return true }
            guard name.hasPrefix(stem + "-"), name.hasSuffix(".json"),
                  let id = UUID(uuidString: String(name.dropFirst(stem.count + 1).dropLast(5))) else { continue }
            return name == SpaceSessionFile.name(for: id, stem: stem)
        }
        return false
    }

    static func belongs(_ file: URL) -> Bool {
        keeps(file.lastPathComponent) && file.deletingLastPathComponent().standardizedFileURL == Store.folder.standardizedFileURL
    }

    static func isFile(_ file: URL) -> Bool {
        (try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]))
            .map { $0.isRegularFile == true && $0.isSymbolicLink == false } ?? false
    }

    /// All files committed at this instant, without racing another rename.
    /// Return nothing partial when a file can't be read.
    public static func snapshot() throws -> [String: Data] {
        try Disk.withFiles {
            let files = try FileManager.default.contentsOfDirectory(at: Store.folder, includingPropertiesForKeys: nil)
            var saved: [String: Data] = [:]
            for file in files where keeps(file.lastPathComponent) {
                guard isFile(file) else { throw CocoaError(.fileReadUnknown) }
                saved[file.lastPathComponent] = try Data(contentsOf: file)
            }
            return saved
        }
    }

    /// A history or profile purge also invalidates saved snapshots.
    public static let didClearNotification = Notification.Name("EdenBackupsCleared")

    static let days = 14
    static let most = 30
    /// How long a space you deleted yourself keeps its tabs here.
    static let deletedFor: TimeInterval = 7 * 24 * 3600

    /// Why a space's session file is going (Session.erase).
    public enum Going: String, Sendable {
        /// Sync deleted the space: kept in removed/.
        case bySync
        /// You deleted it: kept in deleted/ for 7 days.
        case byYou
        /// Gone with its profile, or anything else: not kept.
        case forGood
    }

    public static var folder: URL { Store.folder.appendingPathComponent("Backups", isDirectory: true) }

    /// Disk calls this under the rename lock, once it knows a newer write
    /// hasn't overtaken this one.
    static func before(replacing file: URL, with size: Int) {
        let name = file.lastPathComponent
        guard belongs(file), isFile(file),
              let old = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int
        else { return }
        let files = FileManager.default
        let day = folder.appendingPathComponent(today(), isDirectory: true)
        let copy = day.appendingPathComponent(name)
        if !files.fileExists(atPath: copy.path) {
            let fresh = !files.fileExists(atPath: day.path)
            try? files.createDirectory(at: day, withIntermediateDirectories: true)
            keep(file, as: copy)
            if fresh { prune() }
        }
        if old > 1024, size * 4 < old {
            let shrunk = folder.appendingPathComponent("shrunk", isDirectory: true)
            try? files.createDirectory(at: shrunk, withIntermediateDirectories: true)
            keep(file, as: shrunk.appendingPathComponent("\(stem(name)).\(stamp()).json"))
            trim(shrunk)
        }
    }

    /// `file` was just written with `data`: the same bytes kept in
    /// Backups/latest, what a file that stops reading goes back to first.
    /// A file written once (pins.json, as a rule, the day the pins came)
    /// otherwise has no copy of what it holds anywhere but itself.
    static func wrote(_ file: URL, _ data: Data) {
        let name = file.lastPathComponent
        guard belongs(file) else { return }
        let latest = folder.appendingPathComponent("latest", isDirectory: true)
        try? FileManager.default.createDirectory(at: latest, withIntermediateDirectories: true)
        try? data.write(to: latest.appendingPathComponent(name), options: .atomic)
    }

    /// Called by Disk after cancelling pending writes. A deleted space's
    /// session lives only in its dated archive, never in latest/ or a daily
    /// copy that could bring the deleted tabs back.
    static func setAside(_ file: URL, _ going: Going) {
        let files = FileManager.default
        guard belongs(file) else {
            try? files.removeItem(at: file)
            return
        }
        func removeLiveCopies() {
            for copy in copies(of: file.lastPathComponent) { try? files.removeItem(at: copy) }
            removeUnreadable { $0 == file.lastPathComponent }
        }
        guard isFile(file) else {
            removeLiveCopies()
            return
        }
        let into: URL
        switch going {
        case .bySync: into = folder.appendingPathComponent("removed", isDirectory: true)
        case .byYou: into = folder.appendingPathComponent("deleted", isDirectory: true)
        case .forGood:
            removeLiveCopies()
            try? files.removeItem(at: file)
            return
        }
        try? files.createDirectory(at: into, withIntermediateDirectories: true)
        let base = stem(file.lastPathComponent)
        let when = stamp()
        let to = into.appendingPathComponent("\(base).\(when).json")
        do {
            try files.moveItem(at: file, to: to)
        } catch {
            // A full or blocked archive still permits a rename beside the
            // original. Keep it out of the live names and automatic recovery.
            let aside = Store.file("\(base).\(into.lastPathComponent)-\(UUID()).\(when).json")
            do { try files.moveItem(at: file, to: aside) }
            catch { return } // No safe destination. Do not destroy the last copy.
        }
        removeLiveCopies()
        trim(into)
        expireDeleted()
    }

    /// Archives kept beside their originals follow the same retention and
    /// deletion rules. Require the exact generated name before removing one.
    private static func fallbackArchives(_ kind: String) -> [URL] {
        guard kind == "removed" || kind == "deleted" else { return [] }
        let files = (try? FileManager.default.contentsOfDirectory(at: Store.folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { file in
            let parts = file.lastPathComponent.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 4, parts[3] == "json", Int(parts[2]) != nil,
                  parts[1].hasPrefix(kind + "-"), UUID(uuidString: String(parts[1].dropFirst(kind.count + 1))) != nil,
                  parts[0].hasPrefix("session-") || parts[0].hasPrefix("tabs-"),
                  keeps(String(parts[0]) + ".json") else { return false }
            return isFile(file)
        }
    }

    private static func archives(in directory: URL) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files + fallbackArchives(directory.lastPathComponent)
    }

    /// Clearing history or signing out of everything removes the copies as
    /// well. Finish queued writes first so none can put an old copy back.
    public static func wipe() {
        purge {
            try? FileManager.default.removeItem(at: folder)
            for file in fallbackArchives("removed") + fallbackArchives("deleted") {
                try? FileManager.default.removeItem(at: file)
            }
            removeUnreadable { _ in true }
        }
    }

    /// A day folder holds the state before that day's first write. Keep
    /// older days. Latest and the damaged originals may cover any time.
    public static func wipe(since cutoff: Date, calendar: Calendar = .current) {
        purge {
            let files = FileManager.default
            let first = day(of: cutoff, calendar: calendar)
            for day in dayFolders() where day.lastPathComponent >= first {
                try? files.removeItem(at: day)
            }
            for sub in ["latest", "shrunk"] { try? files.removeItem(at: folder.appendingPathComponent(sub)) }
            for sub in ["removed", "deleted"] {
                let path = folder.appendingPathComponent(sub)
                for file in archives(in: path) where modified(file) >= cutoff { try? files.removeItem(at: file) }
            }
            removeUnreadable { _ in true }
        }
    }

    private static func purge(_ action: () -> Void) {
        Disk.drain()
        Disk.withFiles(action)
        NotificationCenter.default.post(name: didClearNotification, object: nil)
    }

    private static func removeUnreadable(_ matches: (String) -> Bool) {
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: Store.folder.path)) ?? [] {
            guard let range = name.range(of: ".unreadable-") else { continue }
            let original = String(name[..<range.lowerBound]) + ".json"
            if keeps(original), matches(original) { try? files.removeItem(at: Store.file(name)) }
        }
    }

    /// Remove every copy of the deleted profile's rows and of shared files
    /// listing them, including copies made before a list shrank.
    public static func forget(spaces: [UUID]) {
        purge {
            let ids = Set(spaces.flatMap { id in
                ["session", "tabs"].map { SpaceSessionFile.name(for: id, stem: $0) }
            })
            let names = shared.union(ids)
            let files = FileManager.default
            let walk = files.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
            while let file = walk?.nextObject() as? URL {
                guard isFile(file), let base = file.lastPathComponent.split(separator: ".").first else { continue }
                if names.contains(String(base) + ".json") { try? files.removeItem(at: file) }
            }
            for file in fallbackArchives("removed") + fallbackArchives("deleted") {
                if let base = file.lastPathComponent.split(separator: ".").first, ids.contains(String(base) + ".json") {
                    try? files.removeItem(at: file)
                }
            }
            removeUnreadable(names.contains)
        }
    }

    /// Run even when the only file saved today is a brand new one.
    public static func expire(now: Date = Date()) {
        Disk.withFiles { expireDeleted(now: now) }
    }

    /// What you deleted yourself, gone once it is a week old.
    private static func expireDeleted(now: Date = Date()) {
        let deleted = folder.appendingPathComponent("deleted", isDirectory: true)
        for url in archives(in: deleted) where now.timeIntervalSince(modified(url)) > deletedFor {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// The latest written copy, then the others by date.
    static func copies(of name: String) -> [URL] {
        let files = FileManager.default
        let shrunk = (try? files.contentsOfDirectory(at: folder.appendingPathComponent("shrunk"), includingPropertiesForKeys: nil)) ?? []
        let prefix = stem(name) + "."
        let before = shrunk.filter { $0.lastPathComponent.hasPrefix(prefix) && Int(stampOf($0, after: prefix)) != nil }
            .sorted { stampOf($0, after: prefix) > stampOf($1, after: prefix) }
        let byDay = dayFolders().reversed().map { $0.appendingPathComponent(name) }
            .filter { files.fileExists(atPath: $0.path) }
        // The latest first, then newest first across the rest: a shrunk
        // copy is stamped, a day's copy is that day's.
        let latest = [folder.appendingPathComponent("latest").appendingPathComponent(name)]
            .filter { files.fileExists(atPath: $0.path) }
        return latest + (before + byDay).sorted { modified($0) > modified($1) }
    }

    // MARK: -

    private static func keep(_ file: URL, as copy: URL) {
        try? FileManager.default.removeItem(at: copy)
        try? FileManager.default.copyItem(at: file, to: copy)
    }

    private static func dayFolders() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.count == 10 && $0.lastPathComponent.first?.isNumber == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func prune() {
        let all = dayFolders()
        for old in all.dropLast(days) { try? FileManager.default.removeItem(at: old) }
        expireDeleted()
    }

    private static func trim(_ folder: URL) {
        let all = archives(in: folder).sorted { modified($0) > modified($1) }
        for old in all.dropFirst(most) { try? FileManager.default.removeItem(at: old) }
    }

    private static func modified(_ url: URL) -> Date {
        // A copy keeps its file's dates: a stamped copy is ordered by its
        // stamp, and a day's by the start of its day, as it holds what the
        // file was before that day's first write.
        let name = url.lastPathComponent
        if let dot = name.dropLast(5).lastIndex(of: "."), let stamp = Double(name[name.index(after: dot)...].dropLast(5)) {
            return Date(timeIntervalSince1970: stamp / 1000)
        }
        let day = url.deletingLastPathComponent().lastPathComponent
        let parts = day.split(separator: "-").compactMap { Int($0) }
        if parts.count == 3, let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) {
            return date
        }
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date ?? .distantPast
    }

    private static func stem(_ name: String) -> String {
        name.hasSuffix(".json") ? String(name.dropLast(5)) : name
    }

    private static func stampOf(_ url: URL, after prefix: String) -> String {
        String(url.lastPathComponent.dropFirst(prefix.count).dropLast(5))
    }

    /// Milliseconds: two copies of one file in a second each keep a name.
    private static func stamp() -> String { String(Int(Date().timeIntervalSince1970 * 1000)) }

    private static func today() -> String { day(of: Date()) }

    /// A day folder's name: 2026-11-30.
    static func day(of date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
