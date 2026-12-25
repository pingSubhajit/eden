import Foundation
import os

// What macOS keeps by an app's bundle id, brought along when Eden's changes:
// the settings, and WebKit's folders, which hold every site's cookies and
// data, and the extensions' own. Without them a new id is a browser signed
// out of everything. The tabs, pins and history are in Eden's own folder,
// which has no id in its name.
//
// Copied, never moved: the old app can still be opened, and finds everything
// where it left it. On an iPhone or iPad another id is another app, with
// nothing of this one's in reach; there it all comes through iCloud.
//
// What a keychain keeps for one team can't be read by another: the key the
// session cookies are sealed with, a proxy's password and AI keys start over.

enum Carried {
    private static let log = Logger(subsystem: "com.subhajit.eden", category: "Carried")

    /// Everything, once, before the first setting is read — and so before
    /// WebKit has made any folder of its own.
    static func bring(into fresh: UserDefaults) {
        if !fresh.bool(forKey: "carried") {
            // The newest one there is: an older app's are already in it.
            if let old = Identity.former.lazy.compactMap({ UserDefaults.standard.persistentDomain(forName: $0) })
                .first(where: { !$0.isEmpty }) {
                settings(old, into: fresh)
            }
            fresh.set(true, forKey: "carried")
        }
        #if os(macOS)
        guard Bundle.main.bundleIdentifier == Identity.bundle, !fresh.bool(forKey: "carriedSites") else { return }
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        do {
            // Only from the app before this one. The one before that was left
            // behind long ago, and its sites with it.
            if let old = Identity.former.first, old != Identity.former.last {
                try sites(from: old, to: Identity.bundle, in: library)
            }
            fresh.set(true, forKey: "carriedSites")
        } catch {
            // Tried again at the next launch: what did arrive is kept.
            log.error("Sites' data wasn't all carried over: \(error.localizedDescription, privacy: .public)")
        }
        #endif
    }

    /// All but what the old app noted of its own carrying over, which says
    /// nothing of this one's.
    static func settings(_ old: [String: Any], into fresh: UserDefaults) {
        for (key, value) in old where !key.hasPrefix("carried") && fresh.object(forKey: key) == nil {
            fresh.set(value, forKey: key)
        }
        // The window comes back where it was, under the name it has had since.
        if fresh.object(forKey: "NSWindow Frame search") == nil,
           let frame = old["NSWindow Frame office-browser"] as? String {
            fresh.set(frame, forKey: "NSWindow Frame search")
        }
    }

    /// WebKit's folders and the default store's cookies, from one id to
    /// another. What the new id already has stays as it is.
    static func sites(from old: String, to new: String, in library: URL) throws {
        // Down to one store, or one extension: a store is a set of databases
        // that belong together, so it is taken whole or not at all.
        try copy(library.appendingPathComponent("WebKit/\(old)"), to: library.appendingPathComponent("WebKit/\(new)"), into: 2)
        for suffix in ["", ".binarycookies"] {
            try copy(library.appendingPathComponent("HTTPStorages/\(old)\(suffix)"),
                     to: library.appendingPathComponent("HTTPStorages/\(new)\(suffix)"), into: 0)
        }
    }

    /// `depth`: how many levels of folders that are in both places to look
    /// inside for what is missing.
    private static func copy(_ source: URL, to target: URL, into depth: Int) throws {
        let files = FileManager.default
        guard files.fileExists(atPath: source.path) else { return }
        if files.fileExists(atPath: target.path) {
            guard depth > 0, try source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { return }
            for child in try files.contentsOfDirectory(at: source, includingPropertiesForKeys: [.isDirectoryKey]) {
                try copy(child, to: target.appendingPathComponent(child.lastPathComponent), into: depth - 1)
            }
            return
        }
        // Beside it first: a copy cut short is never taken for a whole one.
        let part = target.deletingLastPathComponent().appendingPathComponent(".\(target.lastPathComponent).carried")
        try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? files.removeItem(at: part)
        try files.copyItem(at: source, to: part)
        try files.moveItem(at: part, to: target)
    }
}
