import EdenCore
import SwiftUI
import WebKit

// Spaces: separate sets of tabs in the one window, each with its own
// cookies and sign-ins, and a downloads folder of its own if you like.
//
// Off unless turned on in Settings › Tabs. Until then there is one space,
// the first, and nothing about it shows: its tabs are the session there
// has always been and its sites use the store there has always been, so
// turning spaces on signs nobody out.
//
// A space's sites live in its profile's WebKit store, or one of its own
// made by identifier; history is its profile's (see
// Profiles.swift); the passwords in the keychain, settings and extensions
// are shared by every space. Switching swaps the row of tabs:
// the ones left behind are parked, still playing, and they sleep
// after half an hour as any tab does, pins included unless their site may
// send notifications (Sleep.swift). ⌃1–⌃9 switch, as in Arc.

extension Space {
    /// Its colour, or nil for none — an index out of range from a newer
    /// Eden included.
    var tint: Color? {
        if let gradient, gradient.usable { return gradient.lead }
        return tintIndex.map { Spaces.colours[$0] }
    }
}

enum Spaces {
    /// SpaceAppearance's colours, as drawn.
    static let colours: [Color] = SpaceAppearance.colours.map { Color(red: $0.red, green: $0.green, blue: $0.blue) }

    private static var file: URL { Store.file("spaces.json") }

    /// Every space of every profile, in the order the user arranged them —
    /// made on the spot if there is no list yet (SpacesFile).
    static func read() -> [Space] {
        SpacesFile.spaces(from: saved(), orderKept: orderKept, home: home(of:))
    }

    /// One profile's spaces in their saved order: what a window of that
    /// profile shows, and all it shows.
    static func read(profile: UUID) -> [Space] {
        let saved = saved()
        let all = SpacesFile.spaces(from: saved, orderKept: orderKept, home: home(of:))
        return SpacesFile.spaces(of: profile, in: all, saved: saved, orderKept: orderKept, home: home(of:))
    }

    /// The list as the file has it, unrepaired; none for a file that won't read.
    private static func saved() -> [Space] {
        Store.readRecovering(file, ifMissing: true, onRestore: { Backups.Recovery.spaces.record() }) {
            try? SpacesFile.decode($0)
        } ?? []
    }

    /// Whether a space has been moved: the order is the user's from then on.
    private static var orderKept: Bool { Store.settings.bool(forKey: "spaces.orderKept") }

    /// A profile's home space, for SpacesFile.
    private static func home(of profile: UUID) -> UUID? { Profiles.read().first { $0.id == profile }?.home }

    /// The whole list, every profile's spaces.
    @discardableResult
    static func write(_ spaces: [Space], verify: Bool = false) -> Bool {
        guard let data = try? SpacesFile.encode(spaces) else { return false }
        // At once, as it is read back at once; through Disk, so a write that
        // fails is known (sync waits on it: CloudSync).
        Disk.write(file, now: true) { data }
        // A space must come back with the same sign-ins after a restart.
        if verify, (try? Data(contentsOf: file)) != data { return false }
        MainActor.assumeIsolated { known = Dictionary(spaces.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
        // Every window's list follows (see Browser.init).
        NotificationCenter.default.post(name: changed, object: spaces)
        return true
    }

    /// One profile's spaces as a window now has them, in their order: the
    /// other profiles' are kept as the file has them.
    static func write(_ spaces: [Space], profile: UUID) {
        write(SpacesFile.replacing(profile: profile, in: read(), with: spaces))
    }

    /// The list of spaces changed, in one window or another.
    static let changed = Notification.Name("EdenSpacesChanged")

    /// The space new tabs are made in: the one on screen.
    @MainActor static var current = Space.firstID

    /// Each space's store, made once: WebKit shares processes between views
    /// that ask for the same store object.
    @MainActor private static var stores: [UUID: WKWebsiteDataStore] = [:]
    /// Every space of every profile by its id, as the file last had them:
    /// which profile each is in, and whether it shares that profile's store.
    @MainActor static var known: [UUID: Space] = Dictionary(read().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    /// The profile a space is in: Personal for one that isn't known.
    @MainActor static func profile(of id: UUID) -> UUID { known[id]?.profileID ?? Profile.personalID }

    @MainActor static func ownsStore(_ id: UUID) -> Bool {
        guard let space = known[id] else { return false }
        let home = Profiles.shared.profile(space.profileID).home
        return space.storeKey(profileHome: home) == .space(id)
    }

    /// The store a space's tabs use: its profile's — Personal's being the
    /// store there always was — for the first space of each profile and any
    /// space made signed in with the others; a store of its own otherwise.
    @MainActor static func store(for id: UUID) -> WKWebsiteDataStore {
        let space = known[id] ?? Space(id: id, name: "", colour: 0)
        let profile = space.profileID
        let home = profile == Profile.personalID ? Space.firstID : Profiles.shared.profile(profile).home
        if case .profile(let owner) = space.storeKey(profileHome: home) { return Profiles.store(owner) }
        return storeOfItsOwn(ownStoreID(for: id))
    }

    /// The space ID is shared with other devices. The WebKit store it uses
    /// after a reset is local to this Mac. Older spaces used their own ID.
    @MainActor static func ownStoreID(for space: UUID) -> UUID {
        Store.settings.string(forKey: "spaces.store.\(space)").flatMap(UUID.init(uuidString:)) ?? space
    }

    /// Never resolve through the profile when erasing what a space kept alone.
    @MainActor private static func storeOfItsOwn(_ id: UUID, restoring: Bool = Store.restoresSessions) -> WKWebsiteDataStore {
        if let made = stores[id] { return made }
        Store.madeStore(id)
        let made = WKWebsiteDataStore(forIdentifier: id)
        if Store.keepsSignIns { Store.followSignIns(made) } else { Store.followCookies(made) }
        BrowserProxy.shared.attach(made)
        SessionCookies.shared.keep(made, restoring: restoring)
        stores[id] = made
        return made
    }

    /// A second window must not put the store back into use during a clear.
    @MainActor fileprivate static var changingSignIns: Set<UUID> = []

    /// Retire the old ID before rebuilding any view. Even if WebKit finishes
    /// a response after the wipe, it cannot sign the new store back in.
    @MainActor fileprivate static func replaceStore(for space: UUID, sharing: Bool) {
        let key = "spaces.store.\(space)"
        if sharing {
            Store.settings.removeObject(forKey: key)
        } else {
            Store.settings.set(UUID().uuidString, forKey: key)
        }
    }

    @MainActor fileprivate static func retire(_ store: WKWebsiteDataStore, in browser: Browser) async {
        guard let id = store.identifier, stores[id] === store else { return }
        stores[id] = nil
        browser.forgetDownloads(of: store)
        SessionCookies.shared.forget(store)
        // WebKit may still hold the store until quit. Persist the removal
        // now and wait for the initial wipe before reporting completion.
        scheduleRemoval(of: id)
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    /// The shared store and every space's own made so far. Not a private
    /// tab's: each has a store of its own, out of this list on purpose, so
    /// tracking prevention stays on there whatever the switch says.
    @MainActor static var everyStore: [WKWebsiteDataStore] {
        [Store.websites] + Profiles.madeStores + stores.values
    }

    /// The stores one profile's tabs use: its own and its spaces' own.
    @MainActor static func stores(of profile: UUID) -> [WKWebsiteDataStore] {
        var found: [WKWebsiteDataStore] = [Profiles.store(profile)]
        for space in read(profile: profile) {
            let store = store(for: space.id)
            if !found.contains(where: { $0 === store }) { found.append(store) }
        }
        return found
    }

    /// A space's store and everything in it, gone. What it holds — cookies,
    /// sign-ins, storage, caches — is emptied at once. The store itself
    /// WebKit won't remove while this run still holds on to it, however
    /// closed its tabs, so it is written down and removed at the next
    /// launch if the tries in between don't manage.
    @MainActor static func erase(_ id: UUID) {
        guard id != Space.firstID else { return }
        // And once more a moment later, for what its closing tabs were
        // still writing — the cache of the page on screen, for one.
        let storeID = ownStoreID(for: id)
        Store.settings.removeObject(forKey: "spaces.store.\(id)")
        let store = storeOfItsOwn(storeID, restoring: false)
        stores[storeID] = nil
        eraseStore(store, id: storeID)
    }

    /// A store made by identifier, emptied now and removed once WebKit lets
    /// it go: a space's own, or a profile's (see Profiles.delete).
    /// `store`: nil for one never opened this run, removed by its id alone.
    @MainActor static func eraseStore(_ store: WKWebsiteDataStore?, id: UUID) {
        if let store {
            guard store !== Store.websites else { return }
            SessionCookies.shared.forget(store)
            Browsers.all.first?.forgetDownloads(of: store)
            let everything = WKWebsiteDataStore.allWebsiteDataTypes()
            store.removeData(ofTypes: everything, modifiedSince: .distantPast) {}
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                store.removeData(ofTypes: everything, modifiedSince: .distantPast) {}
            }
        } else {
            SessionCookies.shared.forget(named: id.uuidString)
        }
        scheduleRemoval(of: id)
    }

    @MainActor private static func scheduleRemoval(of id: UUID) {
        let pending = Set(Store.settings.stringArray(forKey: "spaces.erasing") ?? []).union([id.uuidString])
        Store.settings.set(pending.sorted(), forKey: "spaces.erasing")
        sweep()
        for delay in [3.0, 15.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { sweep() }
        }
    }

    /// Every store of a deleted space that is still there, tried again.
    @MainActor static func sweep() {
        let pending = Store.settings.stringArray(forKey: "spaces.erasing") ?? []
        guard !pending.isEmpty else { return }
        // WebKit's removal answers on its main run loop, which only its own
        // objects set up: asked first thing in a run, a deleted profile's
        // store never opened or what the last run left at launch, it crashed
        // the app (EXC_BAD_ACCESS in RunLoop::dispatch). A store kept in
        // memory only sets it up, and writes nothing.
        _ = WKWebsiteDataStore.nonPersistent()
        for text in pending {
            guard let id = UUID(uuidString: text) else { continue }
            Task { @MainActor in
                do { try await WKWebsiteDataStore.remove(forIdentifier: id) } catch {
                    // Gone already is as good as removed; anything else is
                    // tried again later.
                    let left = await WKWebsiteDataStore.allDataStoreIdentifiers
                    guard !left.contains(id) else { return }
                }
                let now = (Store.settings.stringArray(forKey: "spaces.erasing") ?? []).filter { $0 != text }
                Store.settings.set(now, forKey: "spaces.erasing")
            }
        }
    }
}

/// A space's row of tabs while another space is on screen.
struct Parked {
    var tabs: [Tab]
    var active: Tab.ID?
    var splits: [TabSplit] = []
    /// Its groups, as its file has them: kept here so that writing the row,
    /// or coming back to the space, doesn't read and decode the file again
    /// on the main thread. Nil when unknown, for the file to say.
    var groups: [TabGroup]? = nil
    var tabJumps: [Bool: TabJumps] = [:]

    /// The row as it is drawn while it passes during a swipe between spaces,
    /// the same way it is drawn on screen: the tabs in no group and the
    /// groups as they stand, each group under its heading, folded or not as
    /// it was left — a folded one shows only the tab in front, if that is in
    /// it. Drawn flat, every tab in a folded group came out for the length
    /// of the swipe and went back in as the space landed. A pair's other
    /// half isn't a row of its own.
    @MainActor func drawnItems(groupsOn: Bool, splitView: Bool) -> [DrawnItem] {
        let stands: (Tab) -> Bool = { tab in
            !splitView || !splits.contains { $0.tabs.contains(tab.id) && $0.left != tab.id }
        }
        let front = splits.first { pair in active.map(pair.tabs.contains) ?? false }?.left ?? active
        let kept = Dictionary((groupsOn ? (groups ?? []) : []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<UUID>()
        var out: [DrawnItem] = []
        for tab in tabs where tab.pin == nil && stands(tab) {
            guard let id = tab.groupID, let group = kept[id] else {
                out.append(.tab(tab))
                continue
            }
            guard seen.insert(id).inserted else { continue }
            let members = tabs.filter { $0.pin == nil && $0.groupID == id && stands($0) }
            out.append(.group(DrawnGroup(group: group, tabs: group.collapsed ? members.filter { $0.id == front } : members)))
        }
        return out
    }

    /// The same, its groups and its tabs in none apart (the bench's).
    @MainActor func drawn(groupsOn: Bool, splitView: Bool) -> (groups: [DrawnGroup], loose: [Tab]) {
        var groups: [DrawnGroup] = []
        var loose: [Tab] = []
        for item in drawnItems(groupsOn: groupsOn, splitView: splitView) {
            switch item {
            case .tab(let tab): loose.append(tab)
            case .group(let group): groups.append(group)
            }
        }
        return (groups, loose)
    }

    /// A place in a row drawn off screen: a tab in no group, or a group.
    enum DrawnItem: Identifiable {
        case tab(Tab)
        case group(DrawnGroup)

        var id: SideItemID {
            switch self {
            case .tab(let tab): return .tab(tab.id)
            case .group(let drawn): return .group(drawn.group.id)
            }
        }
    }

    /// One group of a row drawn off screen, and the tabs it shows.
    struct DrawnGroup: Identifiable {
        let group: TabGroup
        let tabs: [Tab]
        var id: UUID { group.id }
    }
}

extension Browser {
    var space: Space { spaces.first { $0.id == spaceID } ?? spaces[0] }

    /// Every tab of the spaces not on screen, for the sleep timer.
    var parkedTabs: [Tab] { parked.values.flatMap(\.tabs) }

    /// Where a download lands: the space's folder, or the one in Settings.
    var downloadsFolder: URL {
        guard prefs.usesSpaces, let path = space.downloads else { return prefs.downloads }
        return URL(fileURLWithPath: path)
    }

    /// ⌃1–⌃9, and the menu on the space's dot. With profiles in one window,
    /// a space of another profile brings that profile's window into this
    /// one's place (see OneWindow.swift).
    func switchSpace(to id: UUID) {
        guard prefs.usesSpaces else { return }
        if merges, !spaces.contains(where: { $0.id == id }), Spaces.known[id] != nil {
            Browsers.join(space: id, from: self)
            return
        }
        enter(id)
    }

    func enter(_ id: UUID) {
        guard let to = spaces.firstIndex(where: { $0.id == id }) else { return }
        // Which way the icon at the foot turns over: the way the spaces lie.
        // The card for a new space lies past the last one.
        let here = makingSpace ? spaces.count : (spaces.firstIndex { $0.id == spaceID } ?? 0)
        if to != here { spaceStep = to > here ? 1 : -1 }
        // Going to a space from the card puts it away, as Escape does.
        if makingSpace {
            cancelSpaceCreation()
            makingSpace = false
        }
        guard id != spaceID else { return }
        // Peeks belong to tabs on this space, up or waiting. The next space
        // doesn't keep their pages running out of sight.
        closeAllPeeks()
        cancelTabEdit()
        let returningVideo = parked[id].map { row in
            guard let active = row.active else { return false }
            let visible = prefs.splitView ? row.splits.first { $0.contains(active) }?.tabs ?? [active] : [active]
            return visible.contains { $0 == floating || $0 == pictured }
        } ?? false
        if !returningVideo { leavingSpace() }
        writeSession(now: true)
        for tab in tabs where visibleTabIDs.contains(tab.id) { tab.touch() }

        // The row on screen is parked as it is, sound and all: music or a
        // stream keeps playing in the space you left, as it does in a tab
        // you left. ⇧⌘M, or its speaker, mutes it.
        parked[spaceID] = Parked(tabs: tabs, active: activeID, splits: splits, groups: tabGroups, tabJumps: tabJumps)

        spaceID = id
        sitePanelFollowsSpace()
        // A space kept in memory has its groups with it; one that isn't is
        // read whole just below (restoreSession), groups included.
        tabGroups = parked[id]?.groups ?? []
        tabJumps = parked[id]?.tabJumps ?? [:]
        // The space new pages are made in, when this is the window in front;
        // and the one to come back to, when this is the oldest window.
        if Browsers.front === self || Browsers.front == nil { Spaces.current = id }
        // The oldest window's space is the one the app comes back to; each
        // profile's last space, the one a window of it opens at.
        if Browsers.primary === self { Store.settings.set(id.uuidString, forKey: "space.current") }
        Store.settings.set(id.uuidString, forKey: "space.current.\(profileID.uuidString)")
        if let back = parked.removeValue(forKey: id), !back.tabs.isEmpty {
            // Nothing in front there (left so, or a fresh start, see
            // Session.startFresh): nothing in front here either, beside its
            // pins, as at launch — not the first pin, and no empty tab made
            // for it. One that has gone from the row falls to its first tab
            // that isn't a pin, or to nothing.
            let front = back.active.flatMap { active in
                back.tabs.contains { $0.id == active } ? active : back.tabs.first { $0.pin == nil }?.id
            }
            showRow(back.tabs, active: front, splits: back.splits)
            for tab in tabs where visibleTabIDs.contains(tab.id) {
                if !tab.wake() { tab.revive() }
            }
        } else {
            showRow([], active: nil)
            restoreSession()
        }
        returnSpaceVideo()
        // A blank tab's field stands on it; nothing in front has none.
        editing = active?.isBlank == true
        typed = ""
        // A row read from its file just now may hold tabs whose time ran out
        // while it wasn't in memory (see Closing.swift).
        closeLeftAlone()
        askFocus()
    }

    /// Every other space's row, made ahead of time, so the column can show
    /// the next space beside this one while two fingers bring it in.
    /// Gradually, one space a turn of the run loop, the next ones first, so
    /// a launch with many spaces never holds the window still for all of them.
    func preloadSpaces(gradually: Bool = false) {
        guard gradually else {
            for space in spaces where space.id != spaceID && parked[space.id] == nil {
                parked[space.id] = loadRow(space.id)
            }
            return
        }
        guard prefs.usesSpaces, !retired else { return }
        let at = spaces.firstIndex { $0.id == spaceID } ?? 0
        let next = spaces.indices
            .filter { spaces[$0].id != spaceID && parked[spaces[$0].id] == nil }
            .min { abs($0 - at) < abs($1 - at) }
        guard let next else {
            // All in memory now: the sweep at launch saw only this row.
            closeLeftAlone()
            return
        }
        parked[spaces[next].id] = loadRow(spaces[next].id)
        DispatchQueue.main.async { [weak self] in self?.preloadSpaces(gradually: true) }
    }

    /// The Nth space: of this window's profile, or with profiles in one
    /// window of every profile's, counted through in the menu's order.
    func switchSpace(index: Int) {
        let list = everySpace
        guard list.indices.contains(index) else { return }
        switchSpace(to: list[index].id)
    }

    /// The icon a new space gets unless told: the first no space wears yet.
    var freeIcon: String { SpaceAppearance.freeIcon(among: spaces) }

    /// A new space — signed in where the others are, or starting afresh with
    /// its own cookies and sign-ins. By default it starts empty and on screen.
    func addSpace(named name: String, icon: String? = nil, sharesSignIns: Bool = true) {
        makingSpace = false
        let made = Space(id: UUID(), name: name, colour: 0, icon: icon ?? freeIcon, sharesSignIns: sharesSignIns,
                         profile: profileID == Profile.personalID ? nil : profileID)
        // The profile's first space is its home, not its permanent leftmost
        // position. A newly made space belongs at the right-hand end, even
        // after the home has been moved away from the start.
        spaces.append(made)
        Spaces.write(spaces, profile: profileID)
        if let afterSpaceCreated {
            self.afterSpaceCreated = nil
            afterSpaceCreated(made)
        } else {
            switchSpace(to: made.id)
        }
    }

    /// Dragged to another place among the dots. ⌃1–⌃9 follow the order.
    func moveSpace(_ id: UUID, to index: Int) {
        guard let from = spaces.firstIndex(where: { $0.id == id }), spaces.indices.contains(index), from != index else { return }
        spaces.move(fromOffsets: IndexSet(integer: from), toOffset: index > from ? index + 1 : index)
        Store.settings.set(true, forKey: "spaces.orderKept")
        Spaces.write(spaces, profile: profileID)
    }

    /// "New Space…": the card for a new space, in the column or the bar.
    func askForSpace(then onCreated: ((Space) -> Void)? = nil) {
        afterSpaceCreated = onCreated
        // In place, where the next space would come in, in the column or the
        // bar alike; a question only while the tabs are folded out of sight.
        if !folded || peeking {
            let here = spaces.firstIndex { $0.id == spaceID } ?? 0
            SpaceSwipe.shared.start(for: self)
            SpaceSwipe.shared.slide(self, to: spaces.count, from: here)
        } else {
            Ask.newSpace(
                then: { name, shared in self.addSpace(named: name, sharesSignIns: shared) },
                cancelled: { self.cancelSpaceCreation() }
            )
        }
    }

    func cancelSpaceCreation() {
        afterSpaceCreated = nil
    }

    func renameSpace(_ id: UUID, to name: String) {
        guard let at = spaces.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        spaces[at].name = name
        Spaces.write(spaces, profile: profileID)
    }

    func setSpaceIcon(_ id: UUID, to icon: String) {
        guard let at = spaces.firstIndex(where: { $0.id == id }) else { return }
        spaces[at].icon = icon
        Spaces.write(spaces, profile: profileID)
    }

    /// Save a whole choice at once. Other windows and sync hear only the
    /// finished change, including when Escape restores the original look.
    func changeLook(_ id: UUID, _ change: (inout Space) -> Void) {
        guard let at = spaces.firstIndex(where: { $0.id == id }) else { return }
        var next = spaces[at]
        change(&next)
        guard next != spaces[at] else { return }
        spaces[at] = next
        Spaces.write(spaces, profile: profileID)
    }

    func setSpaceColour(_ id: UUID, to colour: Int) {
        guard SpaceAppearance.colours.indices.contains(colour) else { return }
        changeLook(id) {
            $0.colour = colour
            $0.gradient = nil
            if colour == 0 { $0.strength = nil }
        }
    }

    func setSpaceGradient(_ id: UUID, to gradient: SpaceGradient?) {
        changeLook(id) { space in
            space.gradient = gradient.flatMap {
                guard $0.usable else { return nil }
                return SpaceGradient(colours: $0.stopsInUse, angle: $0.angle, grain: $0.grain)
            }
            if space.gradient == nil && space.tintIndex == nil { space.strength = nil }
        }
    }

    func setSpaceStrength(_ id: UUID, to strength: SpaceStrength) {
        changeLook(id) { $0.strength = strength == .subtle ? nil : strength }
    }

    func setSpaceDownloads(_ id: UUID, to folder: URL?) {
        guard let at = spaces.firstIndex(where: { $0.id == id }) else { return }
        spaces[at].downloads = folder?.path
        Spaces.write(spaces, profile: profileID)
    }

    /// The profile's first space: the one a window shows with spaces off,
    /// and the one that can't be deleted. It is identified by its id, not
    /// the first list position, because the spaces can be reordered.
    var homeSpaceID: UUID {
        profileID == Profile.personalID ? Space.firstID : Profiles.shared.profile(profileID).home
    }

    enum SpaceSignIns {
        case share, separate, clear
    }

    /// A sheet can outlive a space, or another window can change its store
    /// while the sheet is up. Never turn an old answer into a different clear.
    private func canChangeSignIns(_ id: UUID, to choice: SpaceSignIns) -> Bool {
        guard id != Space.firstID, id != homeSpaceID, Spaces.known[id]?.profileID == profileID,
              spaces.contains(where: { $0.id == id }), !Profiles.shared.list.contains(where: { $0.id == id }),
              id != Store.websites.identifier else { return false }
        return Spaces.ownsStore(id) == (choice != .separate)
    }

    func askSpaceSignIns(_ id: UUID, to choice: SpaceSignIns) {
        guard canChangeSignIns(id, to: choice), let space = spaces.first(where: { $0.id == id }) else { return }
        let title: String, detail: String, confirm: String
        switch choice {
        case .share:
            title = "Sign “\(space.name)” In?"
            detail = "Its tabs reopen signed in with your other spaces. Its own downloads in progress stop, and its own cookies and site data are erased from this Mac."
            confirm = "Sign In"
        case .separate:
            title = "Sign “\(space.name)” Out?"
            detail = "Its tabs reopen without cookies or sign-ins. Your other spaces keep their sign-ins."
            confirm = "Sign Out"
        case .clear:
            title = "Clear Sign-ins in “\(space.name)”?"
            detail = "Its downloads in progress stop, and its cookies and site data are erased from this Mac. Its tabs reopen signed out. Your other spaces keep their sign-ins."
            confirm = "Clear Sign-ins"
        }
        Ask.sure(title, detail: detail + " History stays. Unsent text may be lost.", confirm: confirm, returnCancels: true) {
            Task { await self.setSpaceSignIns(id, to: choice) }
        }
    }

    func setSpaceSignIns(_ id: UUID, to choice: SpaceSignIns) async {
        guard canChangeSignIns(id, to: choice), Spaces.changingSignIns.insert(id).inserted else { return }
        defer { Spaces.changingSignIns.remove(id) }
        // Leaving the shared store must never clear the profile's data.
        let retiring = choice == .separate ? nil : Spaces.store(for: id)
        if choice != .clear {
            var all = Spaces.read()
            guard let at = all.firstIndex(where: { $0.id == id && $0.profileID == profileID }) else { return }
            all[at].sharesSignIns = choice == .share
            guard Spaces.write(all, verify: true) else {
                announce("Couldn’t save the space’s sign-in choice")
                return
            }
            spaces = all.filter { $0.profileID == profileID }
        }
        Spaces.replaceStore(for: id, sharing: choice == .share)
        if retiring != nil {
            // The disk keys hash the store and address together. No file
            // listing can identify this store alone. Invalidate in-flight
            // captures as well as both sizes of cached pictures.
            PagePictures.shared.forgetAll()
            PagePictures.covers.forgetAll()
        }
        // WebKit binds the store when the view is made. Every window's
        // visible pages reopen now. Parked and sleeping tabs wait as usual.
        for window in Browsers.all where window.profileID == profileID && window !== self {
            window.reopenAfterSignInChange(id)
        }
        reopenAfterSignInChange(id)
        Browsers.forgetClosedPageState(in: id)
        LittleWindow.rehome(in: id)
        if let retiring {
            await Spaces.retire(retiring, in: self)
            await PagePictures.shared.settled()
            await PagePictures.covers.settled()
        }
    }

    private func reopenAfterSignInChange(_ id: UUID) {
        forgetPageState(in: id)
        let showing = spaceID == id
        let row = (showing ? tabs : parked[id]?.tabs ?? []).filter {
            !$0.shy && $0.address.flatMap({ Browser.extensionHost(of: $0) }) == nil
        }
        if let floating, row.contains(where: { $0.id == floating }) { land(covering: false) }
        if let pictured, row.contains(where: { $0.id == pictured }) { unpicture() }
        let visible = visibleTabIDs
        for tab in row {
            if showing { closePeek(for: tab) }
            tab.rehome(in: id, signInsChanged: true)
            if showing, visible.contains(tab.id), !tab.wake() { tab.revive() }
        }
        guard showing else { return }
        if activeSplit == nil, let active, let window { PaneStage.stages.object(forKey: window)?.show(now: active) }
        sitePanelFollowsSpace(signInsChanged: true)
    }

    /// A space, its tabs, and its cookies and sign-ins, gone. The first one
    /// of the profile stays: it is where everything was before there were spaces.
    func deleteSpace(_ id: UUID, _ reason: Backups.Going = .byYou) {
        guard id != Space.firstID, id != homeSpaceID, let at = spaces.firstIndex(where: { $0.id == id }) else { return }
        if spaceID == id { switchSpace(to: homeSpaceID) }
        closeParkedSpace(id)
        let shared = spaces[at].sharesSignIns == true
        spaces.remove(at: at)
        Spaces.write(spaces, profile: profileID)
        Session.erase(space: id, reason)
        // Gone from the other windows too: their rows there, and the space
        // itself if one was showing it (the list's change moves it).
        for other in Browsers.all where other !== self { other.forget(space: id) }
        Pins.forget(id)
        // A space signed in with the others has nothing of its own to erase:
        // its cookies are theirs.
        if !shared { Spaces.erase(id) }
    }

    /// Spaces turned off: back to the first one. The others are kept, in
    /// case they are turned on again.
    func leaveSpaces() {
        enter(homeSpaceID)
        for (_, row) in parked { for tab in row.tabs { tab.close() } }
        parked = [:]
    }
}

// MARK: - the dot

/// The space on screen, as its icon: at the column's foot, or before the
/// tabs in the row. One icon however many spaces there are; a click opens
/// the menu. When the space changes the icon turns over the way the spaces
/// went — out on one side, the next one in from the other.
struct SpaceDot: View {
    @ObservedObject var browser: Browser
    @State private var hovering = false
    /// What is drawn, a step behind the browser: the space changes in a
    /// frame with nothing animated (see SpaceSwipe.slide), and the icon
    /// turns over just after, on a change of its own.
    @State private var shown: (key: String, symbol: String)?

    static let width: CGFloat = 26

    private var symbol: String { browser.makingSpace ? "plus" : browser.space.symbol }
    private var key: String { browser.makingSpace ? "new" : "\(browser.spaceID.uuidString)-\(browser.space.symbol)" }
    /// The space's colour, if it has one; none while a new one is being made.
    private var tint: Color? {
        guard !browser.makingSpace else { return nil }
        return browser.space.washStrength == .bold && browser.space.look != nil ? Palette.ink : browser.space.tint
    }

    var body: some View {
        Button { SpaceMenu.show(for: browser) } label: {
            ZStack {
                Image(systemName: shown?.symbol ?? symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(tint ?? (hovering ? Palette.ink : Palette.muted))
                    .id(shown?.key ?? key)
                    // The way the tabs go: sideways.
                    .transition(.push(from: browser.spaceStep > 0 ? .trailing : .leading))
            }
            .frame(width: SpaceDot.width, height: 26)
            .clipped()
            .background(
                // A coloured space's dot sits on a wash of its colour, enough
                // to tell spaces apart at the edge of the eye.
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tint.map { $0.opacity(hovering ? 0.24 : 0.14) } ?? (hovering ? Palette.hover : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A right-click, or a ⌃-click, opens the same menu, as on a group.
        .overlay { GroupMenuArea { SpaceMenu.menu(for: browser) } }
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: browser.wash)
        .help("\(browser.space.name) — ⌃1–⌃9, or two fingers sideways over the tabs, to switch")
        .onChange(of: key) { _, now in
            let symbol = symbol
            DispatchQueue.main.async {
                // With Reduce Motion on, the new icon is simply there.
                withAnimation(Motion.reduced ? nil : .easeOut(duration: 0.22)) { shown = (now, symbol) }
            }
        }
        .animation(Motion.quick, value: hovering)
    }
}

/// The dot's menu: the spaces, then what can be done to the one on screen.
@MainActor
enum SpaceMenu {
    /// Menu items call back into Swift through this.
    private final class Action: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func fire() { run() }
    }

    private static var actions: [Action] = []

    private static func item(_ title: String, checked: Bool = false, _ run: @escaping () -> Void) -> NSMenuItem {
        let action = Action(run)
        actions.append(action)
        let item = NSMenuItem(title: title, action: #selector(Action.fire), keyEquivalent: "")
        item.target = action
        item.state = checked ? .on : .off
        return item
    }

    /// A space's icon for the menu, in its colour if it has one.
    private static func image(_ space: Space) -> NSImage? {
        let plain = NSImage(systemSymbolName: space.symbol, accessibilityDescription: nil)
        guard let tint = space.tint else { return plain }
        return plain?.withSymbolConfiguration(.init(paletteColors: [NSColor(tint)]))
    }

    static func show(for browser: Browser) {
        menu(for: browser).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// The menu itself, for show() to pop up, and for the bench to read.
    static func menu(for browser: Browser) -> NSMenu {
        actions = []
        let menu = NSMenu()
        // With profiles in one window, every profile's spaces under its name,
        // ⌃1–⌃9 counting through them all (see OneWindow.swift).
        let lists: [(name: String?, spaces: [Space])] = browser.merges
            ? Profiles.shared.list.map { profile in
                (profile.name, profile.id == browser.profileID ? browser.spaces : Spaces.read(profile: profile.id))
            }
            : [(nil, browser.spaces)]
        var index = 0
        for list in lists where !list.spaces.isEmpty {
            if let name = list.name { menu.addItem(.sectionHeader(title: name)) }
            for space in list.spaces {
                let entry = item(space.name, checked: space.id == browser.spaceID) {
                    browser.switchSpace(to: space.id)
                }
                // The key it has as things stand (Settings › Shortcuts), as
                // the menu bar's Spaces menu shows it: ⌃1–⌃9 unless changed.
                if index < 9 { entry.shortcut("spaces.\(index + 1)") }
                entry.image = image(space)
                menu.addItem(entry)
                index += 1
            }
        }
        menu.addItem(.separator())
        menu.addItem(item("New Space…") { browser.askForSpace() })
        // The profiles, once there is more than one (see Profiles.swift).
        if Profiles.shared.several {
            menu.addItem(.separator())
            let profiles = NSMenu()
            for entry in ProfileMenu.items(for: browser) { profiles.addItem(entry) }
            let holder = NSMenuItem(title: "Profile: \(Profiles.shared.profile(browser.profileID).name)", action: nil, keyEquivalent: "")
            holder.submenu = profiles
            menu.addItem(holder)
        }
        menu.addItem(.separator())
        let here = browser.space
        menu.addItem(item("Rename “\(here.name)”…") {
            Ask.name("Rename Space", placeholder: here.name, initial: here.name, confirm: "Rename") { browser.renameSpace(here.id, to: $0) }
        })
        let icons = NSMenu()
        for (symbol, name) in zip(SpaceAppearance.icons, SpaceAppearance.iconNames) {
            let choice = item(name, checked: here.symbol == symbol) { browser.setSpaceIcon(here.id, to: symbol) }
            choice.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)
            icons.addItem(choice)
        }
        let icon = NSMenuItem(title: "Icon", action: nil, keyEquivalent: "")
        icon.submenu = icons
        menu.addItem(icon)
        let anchor = NSEvent.mouseLocation
        menu.addItem(item("Colour…") {
            DispatchQueue.main.async { SpaceLookPopover.show(for: browser, id: here.id, at: anchor) }
        })
        let signIns = NSMenuItem(title: "Sign-ins", action: nil, keyEquivalent: "")
        let choices = NSMenu()
        choices.autoenablesItems = false
        let own = Spaces.ownsStore(here.id)
        choices.addItem(item("Signed In with Your Other Spaces", checked: !own) {
            browser.askSpaceSignIns(here.id, to: .share)
        })
        let separate = item("Signed Out, with Its Own Cookies", checked: own) {
            browser.askSpaceSignIns(here.id, to: .separate)
        }
        separate.isEnabled = !here.isFirst && here.id != browser.homeSpaceID
        choices.addItem(separate)
        if own {
            choices.addItem(.separator())
            choices.addItem(item("Clear Sign-ins…") { browser.askSpaceSignIns(here.id, to: .clear) })
        }
        signIns.submenu = choices
        menu.addItem(signIns)
        // The order is the swipe's, and ⌃1–⌃9's.
        if let at = browser.spaces.firstIndex(where: { $0.id == here.id }) {
            if at > 0 { menu.addItem(item("Move Left") { browser.moveSpace(here.id, to: at - 1) }) }
            if at < browser.spaces.count - 1 { menu.addItem(item("Move Right") { browser.moveSpace(here.id, to: at + 1) }) }
        }
        // Every group of this space, above the line and under it, folded
        // or opened at once, as in Arc.
        if browser.hasColumnGroups {
            menu.addItem(.separator())
            let fold = item("Fold All Groups") { browser.foldAllGroups(true) }
            fold.isEnabled = browser.canFoldAllGroups
            let unfold = item("Unfold All Groups") { browser.foldAllGroups(false) }
            unfold.isEnabled = browser.canUnfoldAllGroups
            menu.autoenablesItems = false
            menu.addItem(fold)
            menu.addItem(unfold)
            menu.addItem(.separator())
        }
        // Where this space's downloads go, in one place: the folder in
        // Settings, or one of its own.
        let folder = here.downloads.map { URL(fileURLWithPath: $0).lastPathComponent }
        let places = NSMenu()
        places.addItem(item("Same as Settings", checked: folder == nil) { browser.setSpaceDownloads(here.id, to: nil) })
        if let folder {
            places.addItem(item("“\(folder)”", checked: true) {})
        }
        places.addItem(.separator())
        places.addItem(item("Choose Folder…") { Ask.folder { browser.setSpaceDownloads(here.id, to: $0) } })
        let downloads = NSMenuItem(title: "Downloads", action: nil, keyEquivalent: "")
        downloads.submenu = places
        menu.addItem(downloads)
        if !here.isFirst, here.id != browser.homeSpaceID {
            menu.addItem(.separator())
            menu.addItem(item("Delete “\(here.name)”…") {
                Ask.sure("Delete “\(here.name)”?", detail: "Its tabs close, and its cookies and sign-ins are erased from this Mac. History stays.", confirm: "Delete") {
                    browser.deleteSpace(here.id)
                }
            })
        }
        return menu
    }
}

/// The few questions a space's menu asks, as sheets on the window.
@MainActor
enum Ask {
    /// A test run's answer to `sure`, in place of a sheet that a probe
    /// started hidden can't show (`ui confirm on|off`). Never set otherwise.
    @MainActor static var testing: Bool?

    static func tell(_ title: String, detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "OK")
        show(alert) { _ in }
    }

    /// An empty name is taken as no answer.
    static func name(_ title: String, detail: String? = nil, placeholder: String, initial: String = "", confirm: String, then: @escaping (String) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        if let detail { alert.informativeText = detail }
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = placeholder
        field.stringValue = initial
        alert.accessoryView = field
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        show(alert) { ok in
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if ok, !name.isEmpty { then(name) }
        }
    }

    /// A new space's name, and whether it keeps the sign-ins the others
    /// have — for when the column isn't there to hold the card.
    static func newSpace(then: @escaping (String, Bool) -> Void, cancelled: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = "New Space"
        alert.informativeText = "Its own tabs. Signed in where your other spaces are, unless it starts afresh."
        let field = NSTextField(frame: NSRect(x: 0, y: 30, width: 260, height: 24))
        field.placeholderString = "Work"
        let fresh = NSButton(checkboxWithTitle: "Start signed out, with its own cookies", target: nil, action: nil)
        fresh.frame = NSRect(x: 0, y: 0, width: 260, height: 22)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 56))
        box.addSubview(field)
        box.addSubview(fresh)
        alert.accessoryView = box
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        show(alert) { ok in
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ok, !name.isEmpty else { cancelled(); return }
            then(name, fresh.state != .on)
        }
    }

    /// `returnCancels`: Return is Cancel's, for a yes that can't be undone.
    static func sure(_ title: String, detail: String, confirm: String, returnCancels: Bool = false, then: @escaping () -> Void) {
        if Store.testing, let yes = testing {
            if yes { then() }
            return
        }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        let yes = alert.addButton(withTitle: confirm)
        yes.hasDestructiveAction = true
        let no = alert.addButton(withTitle: "Cancel")
        guard returnCancels else {
            show(alert) { ok in if ok { then() } }
            return
        }
        yes.keyEquivalent = ""
        no.keyEquivalent = "\r"
        // A button holds one key, and Cancel gave up Esc for Return: Esc is
        // caught here for it while the question is up.
        let escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === alert.window, event.keyCode == 53 else { return event }
            no.performClick(nil)
            return nil
        }
        show(alert) { ok in
            if let escape { NSEvent.removeMonitor(escape) }
            if ok { then() }
        }
    }

    static func folder(then: @escaping (URL?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use for This Space"
        panel.message = "Downloads in this space go here. Cancel keeps the folder it has."
        guard let window = Links.window else { return }
        panel.beginSheetModal(for: window) { answer in
            if answer == .OK, let url = panel.url { then(url) }
        }
    }

    private static func show(_ alert: NSAlert, _ done: @escaping (Bool) -> Void) {
        guard let window = Links.window else {
            done(alert.runModal() == .alertFirstButtonReturn)
            return
        }
        alert.beginSheetModal(for: window) { done($0 == .alertFirstButtonReturn) }
    }
}

extension Browser {
    /// Close a parked row, bringing any video it owns back first.
    private func closeParkedSpace(_ id: UUID) {
        guard let row = parked[id] else { return }
        if let floating, row.tabs.contains(where: { $0.id == floating }) { land(covering: false) }
        if let pictured, row.tabs.contains(where: { $0.id == pictured }) { unpicture() }
        for tab in parked.removeValue(forKey: id)?.tabs ?? [] { tab.close() }
    }

    /// A space deleted in another window: this window's row there goes.
    func forget(space id: UUID) {
        closeParkedSpace(id)
        record.rows[id.uuidString] = nil
    }
}

/// One space-triggered lift can be in flight while WebKit answers.
struct SpaceFloatRequest {
    private(set) var pending: UUID?

    mutating func begin() -> UUID? {
        guard pending == nil else { return nil }
        let id = UUID()
        pending = id
        return id
    }

    @discardableResult mutating func finish(_ id: UUID) -> Bool {
        guard pending == id else { return false }
        pending = nil
        return true
    }
}
