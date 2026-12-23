import EdenCore
import Foundation
import Observation
import WebKit

// Spaces on iPhone and iPad, as on the Mac: separate sets of tabs, each with
// its name, icon and colour. When spaces are off each profile shows its
// home, keeping the others for when they are turned back on.
//
// All profiles use one spaces.json, by the Mac's rules (SpacesFile).
// Each space keeps its tabs in a file of its own — Personal's in
// tabs.json, as before spaces, the others' beside it — and every space's tabs
// come back at launch, each page made only once it is shown. A private tab
// belongs to no space, and is never written anywhere.

/// Whose a tab is, for as long as it lives: a space's, or private. Every
/// save, close and pop-up goes by it, so a page finishing in one space after
/// another came to the front is still that space's.
enum TabOwner: Hashable {
    case space(UUID)
    case `private`
}

/// All profiles edit one file. A browser sees only its own spaces.
@Observable
final class SpaceLibrary {
    @Observable fileprivate final class Contents {
        var all: [Space] = []
        var orderKept = false
    }

    let profile: Profile
    private let contents: Contents
    var all: [Space] { contents.all }
    private var orderKept: Bool { contents.orderKept }

    init(sharing library: SpaceLibrary, profile: Profile) {
        self.profile = profile
        contents = library.contents
        file = library.file
        store = library.store
        damaged = Backups.Recovery.spaces.pending(profile.id, in: store)
        if space(profile.home) == nil {
            replace([profile.first] + spaces, told: false)
        }
    }

    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let store: UserDefaults
    /// The file wouldn't read, or is gone though it was written: what it
    /// held isn't known, and must not be taken for nothing (Syncing).
    @ObservationIgnored private(set) var damaged = false
    /// Told when the spaces change here — never when they came from another
    /// device (adopt) — so sync sends them.
    @ObservationIgnored var changed: (() -> Void)?

    static let orderKeptKey = "spaces.orderKept"
    static let keptKey = "spaces.kept"

    /// `file`: nil keeps nothing (tests).
    init(file: URL? = Store.file("spaces.json"), store: UserDefaults = Store.settings) {
        profile = .personal
        contents = Contents()
        self.file = file
        self.store = store
        contents.orderKept = store.bool(forKey: SpaceLibrary.orderKeptKey)
        var saved: [Space] = []
        if let file {
            let existed = FileManager.default.fileExists(atPath: file.path)
            func lost() { Backups.Recovery.spaces.record(in: store) }
            if let read = Store.readRecovering(file, ifMissing: true, onRestore: lost, decode: { try? SpacesFile.decode($0) }) {
                saved = read
            } else if existed || store.bool(forKey: SpaceLibrary.keptKey) {
                lost()
            }
            damaged = Backups.Recovery.spaces.pending(Space.personalProfileID, in: store)
        }
        contents.all = SpacesFile.spaces(from: saved, orderKept: contents.orderKept) { _ in nil }
    }

    /// What it holds is known again (Syncing).
    func recovered() {
        if damaged { Backups.Recovery.spaces.finish(profile.id, in: store) }
        damaged = false
    }

    /// This profile's spaces, in their order.
    var spaces: [Space] {
        SpacesFile.spaces(of: profile.id, in: all, saved: all, orderKept: orderKept) { _ in profile.home }
    }

    func space(_ id: UUID) -> Space? { all.first { $0.id == id && $0.profileID == profile.id } }

    /// A new space, at the end.
    @discardableResult
    func add(named name: String, icon: String?, colour: Int, sharesSignIns: Bool,
             gradient: SpaceGradient? = nil, strength: SpaceStrength? = nil) -> Space {
        let made = Space(id: UUID(), name: name, colour: colour, icon: icon ?? SpaceAppearance.freeIcon(among: spaces),
                         sharesSignIns: sharesSignIns, profile: profile.isPersonal ? nil : profile.id,
                         gradient: gradient, strength: strength)
        replace(spaces + [made])
        return made
    }

    /// One space's name, icon or colour, as `edit` leaves it. Whether it has
    /// sign-ins of its own is never changed: its store can't change under its
    /// tabs.
    func edit(_ id: UUID, _ edit: (inout Space) -> Void) {
        var list = spaces
        guard let at = list.firstIndex(where: { $0.id == id }) else { return }
        let before = list[at]
        edit(&list[at])
        list[at].sharesSignIns = before.sharesSignIns
        if list[at].name.trimmingCharacters(in: .whitespaces).isEmpty { return }
        if !store.bool(forKey: looksKey), before.look != list[at].look || before.strength != list[at].strength {
            var touched = Set(store.stringArray(forKey: editsKey) ?? [])
            touched.insert(id.uuidString)
            store.set(Array(touched), forKey: editsKey)
        }
        replace(list)
    }

    private var looksKey: String { "sync.spaceLooks." + profile.id.uuidString }
    private var editsKey: String { looksKey + ".edited" }

    /// Older builds carried appearance records without editing them. Take
    /// those in once before a missing look can mean a deletion. Leave alone
    /// any space the user already recoloured offline after the upgrade.
    func adoptLooks(_ agreed: [String: String]) {
        guard !store.bool(forKey: looksKey) else { return }
        let touched = Set(store.stringArray(forKey: editsKey) ?? [])
        let before = spaces
        let after = SyncItems.adoptingSpaceLooks(agreed, in: before)
        let mark = Disk.mark()
        adopt(zip(before, after).map { touched.contains($0.id.uuidString) ? $0 : $1 })
        guard Disk.drain(since: mark) else { return }
        store.set(true, forKey: looksKey)
        store.removeObject(forKey: editsKey)
    }

    /// The switcher can put spaces from different profiles side by side.
    /// Only the moved space's profile can have changed its own sync order.
    func move(_ id: UUID, before next: UUID?) {
        var list = all
        guard let from = list.firstIndex(where: { $0.id == id && $0.profileID == profile.id }) else { return }
        let to = next.flatMap { next in list.firstIndex { $0.id == next } } ?? list.endIndex
        guard to != from, to != from + 1 else { return }
        list.move(fromOffsets: IndexSet(integer: from), toOffset: to)
        contents.orderKept = true
        store.set(true, forKey: SpaceLibrary.orderKeptKey)
        contents.all = list
        save()
        changed?()
    }

    /// Gone from the list. Never the first space: it is where everything was
    /// before there were spaces.
    func remove(_ id: UUID) {
        guard id != profile.home else { return }
        replace(spaces.filter { $0.id != id })
    }

    /// This profile's spaces as another device left them (Syncing): not told
    /// back as a change of this device's.
    func adopt(_ spaces: [Space]) {
        guard spaces != self.spaces else { return }
        replace(spaces, told: false)
    }

    /// The file written as it is, changed or not: for sync to know it is on
    /// disk (Disk.drain(since:)).
    func save() {
        guard let file else { return }
        let all = all
        Disk.write(file) { try? SpacesFile.encode(all) }
        store.set(true, forKey: SpaceLibrary.keptKey)
    }

    private func replace(_ spaces: [Space], told: Bool = true) {
        // Sync delivers one profile at a time. Refill its places in the
        // switcher so a rename or a sync never regroups the other spaces.
        let updated = SpacesFile.replacing(profile: profile.id, in: [], with: spaces)
        let kept = Set(updated.map(\.id))
        var next = updated.makeIterator()
        var result = all.compactMap { old -> Space? in
            guard old.profileID == profile.id else { return old }
            return kept.contains(old.id) ? next.next() : nil
        }
        result.append(contentsOf: next)
        contents.all = result
        save()
        if told { changed?() }
    }
}

/// The website stores spaces' tabs use: Personal's — the store there always
/// was — for Personal and any space signed in with it, and one of its own,
/// made by identifier, for each other. A test run never touches a real
/// space's store: its spaces get identifiers of the test world's own.
@MainActor
final class WebsiteStores {
    private var made: [UUID: WKWebsiteDataStore] = [:]
    private let settings: UserDefaults

    /// Spaces deleted whose store WebKit hasn't let go of yet, by id.
    static let erasingKey = "spaces.erasing"
    /// A test world's identifiers for its spaces' stores, by space.
    static let probeKey = "spaces.probeStores"
    /// Where a test world's spaces' identifiers start (Store.probeStore):
    /// clear of the ones its own stores use.
    private static let firstProbeKind: UInt32 = 100

    init(settings: UserDefaults = Store.settings) {
        self.settings = settings
    }

    func store(for key: SpaceStoreKey) -> WKWebsiteDataStore {
        let id: UUID
        switch key {
        case .profile(Space.personalProfileID): return Tab.ordinaryStore
        case .profile(let profile): id = profile
        case .space(let space): id = space
        }
        if let store = made[id] { return store }
        let store = WKWebsiteDataStore(forIdentifier: identifier(for: id))
        SessionCookies.shared.keep(store, restoring: true)
        made[id] = store
        return store
    }

    /// The identifier of a space's own store: its id, or in a test run one
    /// of the test world's, kept from one run to the next.
    func identifier(for space: UUID) -> UUID {
        guard Store.testing else { return space }
        var kinds = settings.dictionary(forKey: WebsiteStores.probeKey) as? [String: Int] ?? [:]
        if let kind = kinds[space.uuidString] { return Store.probeStore(UInt32(kind)) }
        let kind = Int(WebsiteStores.firstProbeKind) + kinds.count
        kinds[space.uuidString] = kind
        settings.set(kinds, forKey: WebsiteStores.probeKey)
        return Store.probeStore(UInt32(kind))
    }

    /// Every identifier a test world has given its spaces, for its fresh
    /// start to clear (EdenApp).
    static func probeIdentifiers(in settings: UserDefaults) -> [UUID] {
        let kinds = settings.dictionary(forKey: probeKey) as? [String: Int] ?? [:]
        return kinds.values.map { Store.probeStore(UInt32($0)) }
    }

    /// A deleted space's store and everything in it, gone: written down
    /// first, emptied now, and removed once WebKit lets go of it — at a
    /// later launch, if not in this one.
    func erase(_ space: UUID) {
        let identifier = identifier(for: space)
        SessionCookies.shared.forget(named: identifier.uuidString)
        var pending = Set(settings.stringArray(forKey: WebsiteStores.erasingKey) ?? [])
        pending.insert(identifier.uuidString)
        settings.set(pending.sorted(), forKey: WebsiteStores.erasingKey)
        if let store = made.removeValue(forKey: space) {
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
        }
        sweep()
    }

    /// Every deleted space's store still there, tried again.
    func sweep() {
        for text in settings.stringArray(forKey: WebsiteStores.erasingKey) ?? [] {
            guard let identifier = UUID(uuidString: text), erasable(identifier) else {
                forget(text)
                continue
            }
            // Still in use: tried again once it isn't, at a later launch.
            if made.values.contains(where: { $0.identifier == identifier }) { continue }
            Task {
                do {
                    try await WKWebsiteDataStore.remove(forIdentifier: identifier)
                } catch {
                    // Gone already is as good as removed; anything else is
                    // tried again at the next launch.
                    guard !(await WKWebsiteDataStore.allDataStoreIdentifiers).contains(identifier) else { return }
                }
                forget(text)
            }
        }
    }

    /// Never, in a test run, a store that isn't one of its spaces'.
    private func erasable(_ identifier: UUID) -> Bool {
        guard Store.testing else { return true }
        return WebsiteStores.probeIdentifiers(in: settings).contains(identifier)
    }

    private func forget(_ text: String) {
        let left = (settings.stringArray(forKey: WebsiteStores.erasingKey) ?? []).filter { $0 != text }
        settings.set(left, forKey: WebsiteStores.erasingKey)
    }
}

extension Browser {
    /// This profile's spaces, in their order.
    var spaces: [Space] { library.spaces }

    /// Only the switcher spans profiles. A profile missing on this device
    /// keeps its records on disk but cannot open a space here.
    var switchableSpaces: [Space] {
        guard let profiles, profiles.several else { return spaces }
        return library.all.filter { profiles.browser($0.profileID) != nil }
    }

    func spaceOwner(_ profileID: UUID) -> Browser? {
        profileID == library.profile.id ? self : profiles?.browser(profileID)
    }

    func selectSpace(_ space: Space) {
        guard let owner = spaceOwner(space.profileID), owner.library.space(space.id) != nil else { return }
        owner.enter(space.id)
        profiles?.open(space.profileID)
    }

    /// The space in front.
    var space: Space { library.space(spaceID) ?? library.profile.first }

    /// The tabs of the space in front, in their order.
    var spaceTabs: [Tab] { spaceTabs(in: spaceID) }

    func spaceTabs(in space: UUID) -> [Tab] { tabs.filter { $0.owner == .space(space) } }

    /// The store a tab of `owner` is made with.
    func store(for owner: TabOwner) -> WKWebsiteDataStore {
        switch owner {
        case .private:
            return .nonPersistent()
        case .space(let id):
            // A space gone meanwhile never borrows Personal's sign-ins.
            guard let space = library.space(id) else { return .nonPersistent() }
            return stores.store(for: space.storeKey(profileHome: library.profile.home))
        }
    }

    /// A new space, sharing the profile’s sign-ins or starting afresh with
    /// cookies and sign-ins of its own, in front.
    @discardableResult
    func addSpace(named name: String, icon: String? = nil, colour: Int = 0, sharesSignIns: Bool,
                  gradient: SpaceGradient? = nil, strength: SpaceStrength? = nil) -> Space {
        let made = library.add(named: name, icon: icon, colour: colour, sharesSignIns: sharesSignIns,
                               gradient: gradient, strength: strength)
        // With the pins every space shows, beside an empty tab.
        pinsChanged()
        enter(made.id)
        return made
    }

    /// A space deleted on another device: deleted here as it would be here,
    /// and said if it was in front.
    func spaceDeletedElsewhere(_ space: Space) {
        let inFront = spaceID == space.id
        deleteSpace(space.id, .bySync)
        if inFront { announce("“\(space.name)” was deleted on another device") }
    }

    func spacesPreferenceChanged() {
        for owner in siblings {
            if !settings.usesSpaces { owner.leaveSpaces() }
            owner.pinsChanged()
        }
    }

    /// Spaces turned off: back to the profile’s home. The others keep their tabs,
    /// files and sign-ins, for when they are turned on again.
    func leaveSpaces() {
        enter(library.profile.home)
        // A shared pin in front waits with the others, out of sight.
        if let tab = active, tab.pin != nil, !shownPins.contains(where: { $0.tab === tab }) {
            selectLastOpenTab()
        }
    }
}
