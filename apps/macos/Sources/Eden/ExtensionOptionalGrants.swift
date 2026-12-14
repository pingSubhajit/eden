import EdenCore
import Foundation
import WebKit

// What an extension was given later, through permissions.request, kept as
// Chrome keeps it: until it is given back or the extension is removed.
//
// At load Eden grants what the manifest asked for at install; WebKit keeps
// nothing of what was granted afterwards from one launch to the next. So an
// optional permission someone agreed to was gone at the next launch: an
// extension that asks for "scripting" and every website when you set it up
// found neither after a relaunch, said it was missing a permission, and
// stopped working.
//
// Only what the manifest names as optional and doesn't require is written
// down (a required one is granted at every load anyway), and only what it
// still names is granted again. Given back (permissions.remove), it is
// struck off.

@available(macOS 15.4, *)
@MainActor
enum ExtensionOptionalGrants {
    static func key(_ id: String) -> String { "extensions.optional.\(id)" }

    struct Kept: Equatable {
        var permissions: [String] = []
        var origins: [String] = []
    }

    static func kept(_ id: String, in defaults: UserDefaults = Store.settings) -> Kept {
        let saved = defaults.dictionary(forKey: key(id)) ?? [:]
        return Kept(permissions: saved["permissions"] as? [String] ?? [], origins: saved["origins"] as? [String] ?? [])
    }

    static func save(_ kept: Kept, for id: String, in defaults: UserDefaults = Store.settings) {
        if kept.permissions.isEmpty, kept.origins.isEmpty { defaults.removeObject(forKey: key(id)); return }
        defaults.set(["permissions": kept.permissions.sorted(), "origins": kept.origins.sorted()], forKey: key(id))
    }

    static func forget(_ id: String, in defaults: UserDefaults = Store.settings) {
        defaults.removeObject(forKey: key(id))
    }

    // MARK: what may be kept

    /// Permissions the manifest names as optional and doesn't require.
    nonisolated static func optionalOnly(_ names: [String], required: Set<String>, optional: Set<String>) -> [String] {
        names.filter { optional.contains($0) && !required.contains($0) }
    }

    /// Sites an optional pattern of the manifest covers and no required one
    /// does; never extension pages or files (see Extensions.withheld).
    static func optionalOnly(_ patterns: [WKWebExtension.MatchPattern], required: Set<WKWebExtension.MatchPattern>,
                             optional: Set<WKWebExtension.MatchPattern>) -> [WKWebExtension.MatchPattern] {
        patterns.filter { pattern in
            !Extensions.withheld(pattern)
                && optional.contains { Extensions.covers($0, pattern) }
                && !required.contains { Extensions.covers($0, pattern) }
        }
    }

    // MARK: at load

    /// Granted again as the extension loads, after what its manifest asks
    /// for and before `fence`.
    static func restore(_ context: WKWebExtensionContext, in defaults: UserDefaults = Store.settings) {
        let id = context.uniqueIdentifier
        let found = context.webExtension
        let saved = kept(id, in: defaults)
        let required = Set(found.requestedPermissions.map(\.rawValue))
        let optional = Set(found.optionalPermissions.map(\.rawValue))
        for name in optionalOnly(saved.permissions, required: required, optional: optional) {
            context.setPermissionStatus(.grantedExplicitly, for: WKWebExtension.Permission(rawValue: name))
        }
        let patterns = saved.origins.compactMap { try? WKWebExtension.MatchPattern(string: $0) }
        for pattern in optionalOnly(patterns, required: found.allRequestedMatchPatterns, optional: found.optionalPermissionMatchPatterns) {
            Extensions.grant(pattern, in: context)
        }
    }

    // MARK: while it runs

    /// Writes down what is granted or given back from now on.
    static func observe(_ context: WKWebExtensionContext) -> [NSObjectProtocol] {
        let id = context.uniqueIdentifier
        let center = NotificationCenter.default
        let names: [(Notification.Name, Bool, Bool)] = [
            (WKWebExtensionContext.permissionsWereGrantedNotification, true, false),
            (WKWebExtensionContext.grantedPermissionsWereRemovedNotification, false, false),
            (WKWebExtensionContext.permissionMatchPatternsWereGrantedNotification, true, true),
            (WKWebExtensionContext.grantedPermissionMatchPatternsWereRemovedNotification, false, true),
        ]
        return names.map { name, granted, sites in
            center.addObserver(forName: name, object: context, queue: .main) { [weak context] note in
                let permissions = (note.userInfo?[WKWebExtensionContext.NotificationUserInfoKey.permissions] as? Set<WKWebExtension.Permission>)?.map(\.rawValue) ?? []
                let patterns = Array(note.userInfo?[WKWebExtensionContext.NotificationUserInfoKey.matchPatterns] as? Set<WKWebExtension.MatchPattern> ?? [])
                MainActor.assumeIsolated {
                    guard let context, context.uniqueIdentifier == id else { return }
                    changed(context, permissions: sites ? [] : permissions, patterns: sites ? patterns : [], granted: granted)
                }
            }
        }
    }

    static func changed(_ context: WKWebExtensionContext, permissions: [String], patterns: [WKWebExtension.MatchPattern], granted: Bool,
                        in defaults: UserDefaults = Store.settings) {
        let id = context.uniqueIdentifier
        let found = context.webExtension
        var saved = kept(id, in: defaults)
        let before = saved
        if granted {
            let names = optionalOnly(permissions, required: Set(found.requestedPermissions.map(\.rawValue)),
                                     optional: Set(found.optionalPermissions.map(\.rawValue)))
            saved.permissions = Array(Set(saved.permissions + names))
            let sites = optionalOnly(patterns, required: found.allRequestedMatchPatterns, optional: found.optionalPermissionMatchPatterns)
            saved.origins = Array(Set(saved.origins + sites.map(\.string)))
        } else {
            saved.permissions.removeAll { permissions.contains($0) }
            let gone = Set(patterns.map(\.string))
            saved.origins.removeAll { gone.contains($0) }
        }
        if Set(saved.permissions) != Set(before.permissions) || Set(saved.origins) != Set(before.origins) {
            save(saved, for: id, in: defaults)
        }
    }
}
