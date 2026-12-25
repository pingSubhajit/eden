import Foundation
import os

// What macOS keeps by an app's bundle id, brought along when Eden's changes:
// the settings, and WebKit's folders, which hold every site's cookies and
// data, and the extensions' own. Without them a new id is a browser signed
// out of everything. The tabs, pins and history are in Eden's own folder,
// which has no id in its name.
//
// Copied, never moved, so going back loses nothing. On an iPhone or iPad
// another id is another app, with nothing of this one's in reach; there it
// all comes through iCloud.
//
// What a keychain keeps for one team can't be read by another: the key the
// session cookies are sealed with, a proxy's password and AI keys start over.

enum Carried {
    private static let log = Logger(subsystem: "com.subhajit.eden", category: "Carried")

    /// Everything, once, before the first setting is read — and so before
    /// WebKit has made any folder of its own.
    static func bring(into fresh: UserDefaults) {
        if !fresh.bool(forKey: "carried") {
            for domain in ["", ".devtools.lite", ".devtools.full"] {
                // The newest one there is: an older app's are already in it.
                guard let old = Identity.former.lazy.compactMap({ UserDefaults.standard.persistentDomain(forName: $0 + domain) })
                    .first(where: { !$0.isEmpty }),
                    let target = domain.isEmpty ? fresh : UserDefaults(suiteName: Identity.bundle + domain) else { continue }
                settings(old, into: target)
            }
            fresh.set(true, forKey: "carried")
        }
        #if os(macOS)
        // Only from the app before this one. The one before that was left
        // behind long ago, and its sites with it.
        guard Bundle.main.bundleIdentifier == Identity.bundle, !fresh.bool(forKey: "carriedSites"),
              let old = Identity.former.first, old != Identity.former.last else { return }
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        var done = Set(fresh.stringArray(forKey: "carriedParts") ?? [])
        var problem = sites(from: old, to: Identity.bundle, in: library, done: &done)
        // Again at once: WebKit's processes can outlast the old app by a
        // moment, and take a file away in the middle of its copy.
        if problem != nil { problem = sites(from: old, to: Identity.bundle, in: library, done: &done) }
        if let problem {
            // The rest is tried at the next launch.
            fresh.set(Array(done), forKey: "carriedParts")
            log.error("Sites' data wasn't all carried over: \(problem.localizedDescription, privacy: .public)")
        } else {
            fresh.set(true, forKey: "carriedSites")
            fresh.removeObject(forKey: "carriedParts")
        }
        #endif
    }

    /// What isn't a setting but a note of what the old app did: its own
    /// carrying over, and how far it had got with its iCloud container. None
    /// of it is so of this one's.
    private static let notes = ["carried", "cloud.", "closedPictures.", "layouts."]

    static func settings(_ old: [String: Any], into fresh: UserDefaults) {
        for (key, value) in old where !notes.contains(where: key.hasPrefix) && fresh.object(forKey: key) == nil {
            fresh.set(value, forKey: key)
        }
        // The window comes back where it was, under the name it has had since.
        if fresh.object(forKey: "NSWindow Frame search") == nil,
           let frame = old["NSWindow Frame office-browser"] as? String {
            fresh.set(frame, forKey: "NSWindow Frame search")
        }
    }

    /// The default store's cookies and WebKit's folders, from one id to
    /// another, all but the parts already `done`. Each part is a store, an
    /// extension's state or the like: databases that belong together, taken
    /// whole or not at all, and one that fails doesn't keep the others back.
    /// The first failure, if there was one.
    ///
    /// A part replaces what the new id has in its place: what WebKit made anew
    /// after a failed try, or a test run's. Kept, it would leave you signed
    /// out for good. Sites signed in to there since a failed try go with it.
    static func sites(from old: String, to new: String, in library: URL, done: inout Set<String>) -> Error? {
        let files = FileManager.default
        var problem: Error?
        func names(in folder: String) -> [String] {
            let url = library.appendingPathComponent(folder)
            guard files.fileExists(atPath: url.path) else { return [] }
            do {
                return try files.contentsOfDirectory(atPath: url.path)
            } catch {
                problem = problem ?? error
                return []
            }
        }
        var parts = ["HTTPStorages/\(old).binarycookies", "HTTPStorages/\(old)"]
        for name in names(in: "WebKit/\(old)") {
            let folder = "WebKit/\(old)/\(name)"
            // These two hold one store, or one extension controller, each.
            let several = name == "WebsiteDataStore" || name == "WebExtensions"
            parts += several ? names(in: folder).map { "\(folder)/\($0)" } : [folder]
        }
        for part in parts where !done.contains(part) {
            let source = library.appendingPathComponent(part)
            guard files.fileExists(atPath: source.path) else { continue }
            let target = library.appendingPathComponent(part.replacingOccurrences(of: "/\(old)", with: "/\(new)"))
            let folder = target.deletingLastPathComponent()
            // Beside it first: a copy cut short is never taken for a whole one.
            let copy = folder.appendingPathComponent(".\(target.lastPathComponent).carried")
            do {
                try files.createDirectory(at: folder, withIntermediateDirectories: true)
                try? files.removeItem(at: copy)
                try files.copyItem(at: source, to: copy)
                if files.fileExists(atPath: target.path) { try files.removeItem(at: target) }
                try files.moveItem(at: copy, to: target)
                done.insert(part)
            } catch {
                try? files.removeItem(at: copy)
                problem = problem ?? error
            }
        }
        return problem
    }
}
