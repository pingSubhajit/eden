import EdenCore
import Foundation
import Observation

/// The same record as profiles.json on Mac. Profile names and membership
/// are local. Each profile's contents have their own iCloud scope.
struct Profile: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    let home: UUID

    static let personal = Profile(id: Space.personalProfileID, name: "Personal", home: Space.firstID)
    var isPersonal: Bool { id == Space.personalProfileID }
    var first: Space {
        isPersonal ? .first() : Space(id: home, name: name, colour: 0, icon: "house", sharesSignIns: true, profile: id)
    }
}

/// A browser stays with its profile for life. A page finishing a load after
/// a switch still writes to the history and tab session it started with.
@Observable
final class Profiles {
    let personal: Browser
    private(set) var current: Browser
    private(set) var list: [Profile] = [.personal]
    private var others: [UUID: Browser] = [:]
    private let file: URL
    private var store: UserDefaults { personal.settings.store }
    private static let activeKey = "profiles.active"
    private static let deletingKey = "profiles.deleting"
    var several: Bool { list.count > 1 }
    var browsers: [Browser] { [personal] + list.compactMap { others[$0.id] } }
    var error: String?

    init(personal: Browser, file: URL = Store.file("profiles.json")) {
        self.personal = personal
        current = personal
        self.file = file
        personal.profiles = self
        let saved = Store.readRecovering(file, ifMissing: true) { try? JSONDecoder().decode([Profile].self, from: $0) } ?? []
        if let first = saved.first(where: \.isPersonal) { list[0].name = first.name }
        var ids: Set<UUID> = [Space.personalProfileID, Space.firstID]
        for profile in saved where !profile.isPersonal {
            guard ids.insert(profile.id).inserted, ids.insert(profile.home).inserted,
                  !personal.library.all.contains(where: {
                      $0.id == profile.id || ($0.id == profile.home && $0.profileID != profile.id)
                  }) else { continue }
            list.append(profile)
            attach(profile)
        }
        for (id, spaces) in pending {
            if others[id] != nil { delete(id) }
            else if profile(id) == nil { finishDeleting(id, spaces: spaces) }
        }
        if let last = store.string(forKey: Self.activeKey).flatMap(UUID.init), let browser = others[last] {
            current = browser
        }
        personal.downloads.browser = current
    }

    func profile(_ id: UUID) -> Profile? { list.first { $0.id == id } }
    func browser(_ id: UUID) -> Browser? { id == Space.personalProfileID ? personal : others[id] }

    private func attach(_ profile: Profile) {
        let folder = file.deletingLastPathComponent()
        let browser = Browser(history: History(file: "history-\(profile.id).json"),
                              bookmarks: BookmarkStore(file: folder.appendingPathComponent("bookmarks-\(profile.id).json")),
                              settings: personal.settings, curtain: personal.curtain,
                              library: SpaceLibrary(sharing: personal.library, profile: profile),
                              pins: PinStore(sharing: personal.pins, profile: profile.id),
                              stores: personal.stores, downloads: personal.downloads,
                              sessionFile: folder.appendingPathComponent("tabs-\(profile.home).json"))
        browser.sync = personal.sync
        browser.profiles = self
        others[profile.id] = browser
    }

    func open(_ id: UUID) {
        guard let next = browser(id), current !== next else { return }
        current.idle.watch(false)
        current.protectPrivateTabs()
        current = next
        personal.selectionChanged?()
        store.set(id.uuidString, forKey: Self.activeKey)
        personal.downloads.browser = next
        if AppDelegate.browser?.profiles === self { AppDelegate.browser = next }
    }

    @discardableResult
    func add(_ proposed: String) -> Profile? {
        let name = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let made = Profile(id: UUID(), name: name, home: UUID())
        guard write(list + [made]) else { return nil }
        attach(made)
        personal.sync?.profilesChanged()
        open(made.id)
        return made
    }

    func rename(_ id: UUID, to proposed: String) {
        let name = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = list.firstIndex(where: { $0.id == id }) else { return }
        var next = list
        next[index].name = name
        _ = write(next)
    }

    /// Keep every space id until its session and backup copies are gone.
    /// The spaces file may already have landed when the app is interrupted.
    private var pending: [UUID: [UUID]] {
        get {
            guard let data = store.data(forKey: Self.deletingKey) else { return [:] }
            return (try? JSONDecoder().decode([UUID: [UUID]].self, from: data)) ?? [:]
        }
        set {
            if newValue.isEmpty { store.removeObject(forKey: Self.deletingKey) }
            else { store.set(try? JSONEncoder().encode(newValue), forKey: Self.deletingKey) }
        }
    }

    func delete(_ id: UUID) {
        guard let browser = others[id] else { return }
        if current === browser { open(Space.personalProfileID) }
        let spaces = pending[id] ?? browser.spaces.map(\.id)
        pending[id] = spaces
        others[id] = nil
        personal.sync?.profilesChanged()
        let mark = Disk.mark()
        browser.retireProfile(spaces)
        for name in ["history-\(id)-erased.json", "bookmarks-\(id).json"] {
            Disk.remove(file.deletingLastPathComponent().appendingPathComponent(name))
        }
        guard Disk.drain(since: mark) else {
            error = "Eden couldn’t finish deleting this profile. It will try again at launch."
            return
        }
        guard write(list.filter { $0.id != id }) else { return }
        finishDeleting(id, spaces: spaces)
    }

    private func finishDeleting(_ id: UUID, spaces: [UUID]) {
        Backups.forget(spaces: spaces)
        for key in ["space.current.\(id)", "bookmarks.brought.\(id)"] { store.removeObject(forKey: key) }
        pending[id] = nil
    }

    private func write(_ next: [Profile]) -> Bool {
        let mark = Disk.mark()
        Disk.write(file, now: true) { try? JSONEncoder().encode(next) }
        guard Disk.drain(since: mark) else {
            error = "Eden couldn’t save your profiles. Check the free space on this device."
            return false
        }
        list = next
        return true
    }
}
