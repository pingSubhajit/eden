import EdenCore
import Foundation
import Observation

/// Syncable settings keep the Mac's keys. Preferences specific to this
/// phone never enter the sync item list.
@Observable
final class Settings {
    var phone: PhonePreferences {
        didSet { store.set(try? JSONEncoder().encode(phone), forKey: "phone.options") }
    }

    var sites: [String: SiteOptions] {
        didSet { store.set(try? JSONEncoder().encode(sites), forKey: "siteOptions") }
    }

    var keywords: [Keyword] {
        didSet {
            store.set(try? JSONEncoder().encode(keywords), forKey: Keys.keywords)
            if keywords != oldValue { changed?() }
        }
    }

    /// Where words typed in the address field are searched.
    var engine: Engine {
        didSet {
            store.set(engine.rawValue, forKey: Keys.engine)
            if engine != oldValue { changed?() }
        }
    }

    /// Only the switch travels through iCloud. Each device asks the engine itself.
    var suggestions: Bool {
        didSet {
            store.set(suggestions, forKey: EngineSuggest.preferenceKey)
            if suggestions != oldValue { changed?() }
        }
    }

    /// The custom search address, with %s where the words go.
    var customEngine: String {
        didSet {
            store.set(customEngine, forKey: Keys.customEngine)
            if customEngine != oldValue { changed?() }
        }
    }

    /// Ads and trackers blocked before they load (Shield). On unless turned off.
    var blocks: Bool {
        didSet {
            store.set(blocks, forKey: Keys.blocks)
            if blocks != oldValue { changed?() }
        }
    }

    /// Offering the current page starts off on iPhone and iPad. This
    /// device can still receive a page when offering is off.
    var handsOff: Bool {
        didSet { store.set(handsOff, forKey: Keys.handsOff) }
    }

    /// Reading mode asks a site for the Markdown copy of a page first, as the
    /// Mac can: the article as its writer gave it. Off unless turned on.
    var readsTwins: Bool {
        didSet { store.set(readsTwins, forKey: Keys.readsTwins) }
    }

    /// Tabs, bookmarks, history and these settings synced with your other
    /// devices through iCloud (Syncing). On unless turned off.
    var syncs: Bool {
        didSet { store.set(syncs, forKey: Keys.syncs) }
    }

    /// Separate sets of tabs, each with its own name, icon and sign-ins
    /// (Spaces.swift). Off unless turned on, as on the Mac.
    var usesSpaces: Bool {
        didSet {
            store.set(usesSpaces, forKey: Keys.usesSpaces)
            if usesSpaces != oldValue { changed?() }
        }
    }

    /// The space in front when Eden was left: this device's alone.
    var currentSpace: UUID {
        didSet { store.set(currentSpace.uuidString, forKey: Keys.currentSpace) }
    }

    /// Told when a setting that syncs changes, here or from another device.
    @ObservationIgnored var changed: (() -> Void)?
    @ObservationIgnored let store: UserDefaults

    func selection(for profile: Profile) -> UUID {
        if profile.isPersonal { return currentSpace }
        return store.string(forKey: "space.current.\(profile.id)").flatMap(UUID.init) ?? profile.home
    }

    func select(_ space: UUID, for profile: Profile) {
        if profile.isPersonal { currentSpace = space }
        else { store.set(space.uuidString, forKey: "space.current.\(profile.id)") }
    }

    enum Keys {
        static let keywords = "search.keywords"
        static let engine = "search.engine"
        static let customEngine = "search.custom"
        static let blocks = "shield"
        static let handsOff = "handoff"
        static let syncs = "sync.icloud"
        static let readsTwins = "reader.twins"
        static let usesSpaces = "spaces"
        static let currentSpace = "space.current"
        static let ownership = "sync.ownership"
        static let deletingSpaces = "spaces.deleting"
        static let foldersFingerprint = "sync.folders"
        static let broughtBookmarks = "bookmarks.brought"
    }

    init(store: UserDefaults = Store.settings) {
        self.store = store
        let options = store.data(forKey: "phone.options").flatMap {
            try? JSONDecoder().decode(PhonePreferences.self, from: $0)
        } ?? PhonePreferences()
        phone = options
        keywords = store.data(forKey: Keys.keywords).flatMap { try? JSONDecoder().decode([Keyword].self, from: $0) } ?? []
        suggestions = store.object(forKey: EngineSuggest.preferenceKey) as? Bool
            ?? options.suggestions ?? EngineSuggest.enabledByDefault
        sites = store.data(forKey: "siteOptions").flatMap {
            try? JSONDecoder().decode([String: SiteOptions].self, from: $0)
        } ?? [:]
        broughtBookmarks = Set((store.stringArray(forKey: Keys.broughtBookmarks) ?? []).compactMap(UUID.init(uuidString:)))
        engine = store.string(forKey: Keys.engine).flatMap(Engine.init(rawValue:)) ?? .standard
        customEngine = store.string(forKey: Keys.customEngine) ?? ""
        blocks = store.object(forKey: Keys.blocks) as? Bool ?? true
        handsOff = store.bool(forKey: Keys.handsOff)
        syncs = store.object(forKey: Keys.syncs) as? Bool ?? true
        readsTwins = store.bool(forKey: Keys.readsTwins)
        usesSpaces = store.bool(forKey: Keys.usesSpaces)
        currentSpace = store.string(forKey: Keys.currentSpace).flatMap(UUID.init(uuidString:)) ?? Space.firstID
    }

    /// The search address words go to, with %s where they go: the Mac's
    /// custom one when that is the engine and it has one, else the engine's.
    var searchTemplate: String {
        engine == .custom && !customEngine.contains("%s") ? Engine.standard.template(custom: "")
            : engine.template(custom: customEngine)
    }

    // MARK: - sync

    /// The settings that sync, as the Mac's items for the same settings
    /// (SyncSettings there): the same keys, the same JSON.
    static let keywordItem = "set:" + Keys.keywords
    static let suggestionItem = "set:" + EngineSuggest.preferenceKey
    static let synced = Set(["set:" + Keys.engine, "set:" + Keys.customEngine, "set:" + Keys.blocks,
                             suggestionItem, keywordItem]).union(spaceSettings)

    /// The spaces setting: synced once this device speaks for it (Syncing's
    /// AppScope), carried before. Pinned rows and pins going home are always
    /// on now, as on the Mac (#8): their settings are carried for an Eden
    /// from before, never written or deleted here.
    static let spaceSettings: Set<String> = ["set:" + Keys.usesSpaces]

    var syncItems: [String: String] {
        var out: [String: String] = [:]
        out["set:" + Keys.engine] = SyncMerge.text(engine.rawValue)
        out["set:" + Keys.customEngine] = SyncMerge.text(customEngine)
        out["set:" + Keys.blocks] = SyncMerge.text(blocks)
        if !untouched(Self.keywordItem) { out[Self.keywordItem] = SyncMerge.text(keywords) }
        if !untouched(Self.suggestionItem) { out[Self.suggestionItem] = SyncMerge.text(suggestions) }
        out["set:" + Keys.usesSpaces] = SyncMerge.text(usesSpaces)
        return out
    }

    /// Whether a setting that syncs ("set:…") was never chosen on this
    /// device: its default, not a choice.
    func untouched(_ item: String) -> Bool {
        store.object(forKey: String(item.dropFirst(4))) == nil
    }

    /// Which version of what it speaks for each sync scope has taken over
    /// (Syncing): this device's alone.
    func ownership(of scope: String) -> Int {
        (store.dictionary(forKey: Keys.ownership) as? [String: Int])?[scope] ?? 0
    }

    /// Spaces being deleted: written down before anything goes, so a launch
    /// after a crash finishes the job (Browser.deleteSpace).
    var deletingSpaces: [UUID: Backups.Going] {
        get {
            var pending: [UUID: Backups.Going] = [:]
            // Older versions recorded just the IDs of user deletions.
            for name in store.stringArray(forKey: Keys.deletingSpaces) ?? [] {
                if let id = UUID(uuidString: name) { pending[id] = .byYou }
            }
            for (name, reason) in store.dictionary(forKey: Keys.deletingSpaces) ?? [:] {
                if let id = UUID(uuidString: name), let reason = reason as? String {
                    pending[id] = Backups.Going(rawValue: reason) ?? .byYou
                }
            }
            return pending
        }
        set {
            let names = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.uuidString, $0.value.rawValue) })
            store.set(names, forKey: Keys.deletingSpaces)
        }
    }

    /// The fingerprint of the folders of pinned rows a sync scope last took
    /// in (PinFolderSync): this device's alone. Nil when it never has.
    func foldersFingerprint(of scope: String) -> String? {
        (store.dictionary(forKey: Keys.foldersFingerprint) as? [String: String])?[scope]
    }

    func setFoldersFingerprint(_ fingerprint: String, of scope: String) {
        var all = store.dictionary(forKey: Keys.foldersFingerprint) as? [String: String] ?? [:]
        all[scope] = fingerprint
        store.set(all, forKey: Keys.foldersFingerprint)
    }

    /// Mark each bookmark only after its pin has reached disk.
    var broughtBookmarks: Set<UUID> {
        didSet {
            store.set(broughtBookmarks.map(\.uuidString).sorted(), forKey: Keys.broughtBookmarks)
            if broughtBookmarks != oldValue { changed?() }
        }
    }

    func setOwnership(_ version: Int, of scope: String) {
        var all = store.dictionary(forKey: Keys.ownership) as? [String: Int] ?? [:]
        all[scope] = version
        store.set(all, forKey: Keys.ownership)
    }

    /// An older phone carried this item without applying it. If it already
    /// matches the server there will be no change for sync to deliver.
    func adoptSearchSettings(from agreed: [String: String]) {
        if untouched(Self.keywordItem), let text = agreed[Self.keywordItem], let value = Self.shortcuts(text) {
            keywords = value
        }
        if untouched(Self.suggestionItem), let text = agreed[Self.suggestionItem],
           let value = SyncMerge.value(Bool.self, text) {
            suggestions = value
        }
    }

    static func shortcuts(_ text: String) -> [Keyword]? {
        guard let keys = SyncMerge.value([Keyword].self, text), Set(keys.map(\.id)).count == keys.count,
              keys.allSatisfy({ Keyword.accepts($0.template) }) else { return nil }
        return keys
    }

    /// The settings as your devices now agree on them.
    func applySynced(_ live: [String: String]) {
        if let raw = live["set:" + Keys.engine].flatMap({ SyncMerge.value(String.self, $0) }),
           let value = Engine(rawValue: raw), value != engine {
            engine = value
        }
        if let value = live["set:" + Keys.customEngine].flatMap({ SyncMerge.value(String.self, $0) }), value != customEngine {
            customEngine = value
        }
        if let text = live[Self.keywordItem], let value = Self.shortcuts(text),
           value != keywords || untouched(Self.keywordItem) {
            keywords = value
        }
        if let text = live[Self.suggestionItem], let value = SyncMerge.value(Bool.self, text),
           value != suggestions || untouched(Self.suggestionItem) {
            suggestions = value
        }
        if let value = live["set:" + Keys.blocks].flatMap({ SyncMerge.value(Bool.self, $0) }), value != blocks {
            blocks = value
        }
        if let value = live["set:" + Keys.usesSpaces].flatMap({ SyncMerge.value(Bool.self, $0) }), value != usesSpaces {
            usesSpaces = value
        }
    }
}
