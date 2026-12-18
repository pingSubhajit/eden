import EdenCore
import SwiftUI

// iPhone's tabs, as the iPhone's own app switcher shows apps: each tab a
// card of its page, its site's icon and name above it, in a deck you swipe
// through sideways — the one you were just on at the front, the rest
// stacked behind it to the left, the newer sliding away right as you go
// back. Swipe a card up to close it; tap it, or pull it down, and it grows
// back into its page (DeckDirector's zoom). Each space is a room of its
// own, wearing its colour only on its icon, and private a dark one; the
// room's pins follow the device stacks. Beside the rooms a More menu holds
// what the deck does less often. iPad has its sidebar instead.

/// The overview, drawn over the browser.
struct TabOverview: View {
    let browser: Browser
    @Binding var showingPrivate: Bool
    /// The page's zoom into its card and out again (DeckDirector).
    let director: DeckDirector
    /// What is typed in the search field of the bar at the foot, which the
    /// browser draws: the cards shown are those it matches.
    let query: String
    /// A new tab in the room shown, to type in, as the bar's + makes one.
    let newTab: () -> Void
    /// A tab picked, or nil for Done: the browser goes back to it, from a
    /// card pulled down at the finger's speed (of the zoom's whole way per
    /// second, towards the deck).
    let leave: (Tab?, CGFloat) -> Void

    /// The card at the front of the deck.
    @State private var focus: Tab.ID?
    @State private var renaming: Tab?
    @State private var managingSpaces = false
    private struct GroupEdit {
        let group: DeviceTabs.Group?
        let tabs: [Tab]
    }
    @State private var rootID = UUID()
    @State private var remoteIDs = RemoteCardIDs()
    @State private var path: [UUID] = []
    @State private var travel = StackTravel()
    @State private var stacks = StackPositions()
    @State private var opening: UUID?
    @State private var closingStack: UUID?
    @State private var positions: [UUID: UUID] = [:]
    @State private var editing: GroupEdit?
    @State private var groupName = ""
    @State private var deletingPin: ShownPin?
    @State private var closing: Elsewhere.Offer?
    @State private var closingGroup: DeviceTabs.Group?
    @State private var showingSettings = false
    @State private var confirmingCloseAll = false
    /// The selected room's capsule, which slides from chip to chip.
    @Namespace private var roomSpace
    @State private var squaresID = UUID()
    @State private var jump = 0
    @State private var asking: PinAsk?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var remotePictures = RemotePictures()

    init(browser: Browser, showingPrivate: Binding<Bool>, director: DeckDirector, query: String,
         target: StartTarget? = nil, newTab: @escaping () -> Void, leave: @escaping (Tab?, CGFloat) -> Void) {
        self.browser = browser
        _showingPrivate = showingPrivate
        self.director = director
        self.query = query
        self.newTab = newTab
        self.leave = leave
        if let target, !showingPrivate.wrappedValue {
            switch target {
            case .device(let device):
                let ids = RemoteCardIDs()
                let id = ids.id(device)
                _remoteIDs = State(initialValue: ids)
                _path = State(initialValue: [id])
                _focus = State(initialValue: id)
            case .pinned:
                switch DeckPins(browser.pinPlaces).rows.first {
                case .folder(let folder, _): _focus = State(initialValue: folder.id)
                case .pin(let pin): _focus = State(initialValue: pin.tab.id)
                case nil:
                    let id = UUID()
                    _squaresID = State(initialValue: id)
                    _focus = State(initialValue: id)
                }
            }
            return
        }
        _focus = State(initialValue: browser.activeID)
        // Start inside the stack before the first frame of the page zoom.
        // Folder membership belongs to the pin, local groups to the tab.
        if let tab = browser.active, tab !== browser.draft, !tab.isPrivate {
            if let pin = browser.pinDef(of: tab) {
                if pin.listed == true, let folder = pin.group, !browser.pins.isShared(pin.id) {
                    _path = State(initialValue: [folder])
                }
            } else if let group = tab.group {
                _path = State(initialValue: [group.id])
            }
        }
    }

    /// A tab thrown away here, as much of it as the toast's Reopen brings
    /// back.
    private struct Thrown {
        let title: String
        let nickname: String?
        let url: URL
        let owner: TabOwner
        let after: Tab.ID?
        let group: DeviceTabs.Group?
    }

    /// What the search asks for, nothing when it is empty or only spaces.
    private var searchWords: String { query.trimmingCharacters(in: .whitespaces).lowercased() }

    /// The room's tabs, in their own order: each keeps its place, and the
    /// deck opens at the one in front, wherever it is.
    private var room: [Tab] { showingPrivate ? browser.privateTabs : browser.looseTabs }

    /// Those the search matches, by name or address; all of them unsearched.
    private var deck: [Tab] { browser.matchingTabs(query, private: showingPrivate) }

    private var hasPins: Bool { !showingPrivate && browser.hasPinPlaces }

    var body: some View {
        let pins = DeckPins(showingPrivate ? [] : browser.pinPlaces)
        let cards = rootCards(deck, pins: pins)
        let levels = layers(cards)
        let shown = levels.dropFirst().map(\.id)
        let requests = devicePages(levels)
        let pages = room + pins.pages.map(\.tab)
        let wanted: [UUID] = director.resting ? pages.map(\.id) : []
        content(levels, pins: pins, shown: shown)
        .alert(editing?.group == nil ? "New Group" : "Rename Group",
               isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }),
               presenting: editing) { change in
            TextField("Group name", text: $groupName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let name = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
                let group = DeviceTabs.Group(id: change.group?.id ?? UUID(), name: name, colour: change.group?.colour)
                let members = change.group == nil ? change.tabs : browser.members(of: group.id)
                browser.assign(group, to: members)
                focus = group.id
            }.disabled(groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert("Close “\(closingGroup?.name ?? "")”?",
               isPresented: Binding(get: { closingGroup != nil }, set: { if !$0 { closingGroup = nil } }),
               presenting: closingGroup) { group in
            Button("Close Group", role: .destructive) { browser.closeWithUndo(browser.members(of: group.id)) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("All tabs in this group will close.") }
        .alert("Delete Pin?",
               isPresented: Binding(get: { deletingPin != nil }, set: { if !$0 { deletingPin = nil } }),
               presenting: deletingPin) { pin in
            Button("Delete Pin", role: .destructive) { browser.deleteClosedPin(pin) }
            Button("Cancel", role: .cancel) {}
        } message: { pin in
            Text("This removes “\(pin.def.label)” from everywhere it’s pinned, including synced devices.")
        }
        .alert("Close tab on \(closing?.deviceName ?? "")?",
               isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } }),
               presenting: closing) { target in
            Button("Close Tab", role: .destructive) {
                if let device = browser.elsewhere.first(where: { $0.device == target.device }) {
                    browser.sync?.close(target.page, on: device)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            Text("“\(target.page.shownTitle)”")
        }
        // Once the deck is at rest: not under a finger lifting the page, which
        // may yet go back to it.
        .task(id: wanted) {
            guard director.resting else { return }
            let cards = pages
            let front = cards.firstIndex { $0.id == browser.activeID } ?? cards.count - 1
            CardPictures.shared.want(cards.indices.sorted { abs($0 - front) < abs($1 - front) }.map { cards[$0] })
        }
        .task(id: PreviewQueue(pages: requests, device: levels.dropFirst().first?.device?.device)) {
            await remotePictures.fill(requests, visit: levels.dropFirst().first?.device != nil)
        }
        .onDisappear { CardPictures.shared.stop() }
        // The space changed from elsewhere, as by turning spaces off in
        // Settings: the deck opens at the tab in front there.
        .onChange(of: browser.spaceID) { path = []; focus = browser.activeID }
    }

    private func content(_ levels: [DeckItem], pins: DeckPins, shown: [UUID]) -> some View {
        StackSurface(travel: travel) {
            VStack(spacing: 0) {
                ComesWithDeck(director: director) {
                    header(pins, levels: levels)
                }
                .chromeText()
                // Private is the last chip. Each room enters and leaves
                // through its own edge, even when it has no cards yet.
                ZStack {
                    if showingPrivate {
                        roomContents(levels)
                            .transition(reduceMotion ? .opacity : .move(edge: .trailing))
                    } else {
                        roomContents(levels)
                            .id(browser.spaceID)
                            .transition(reduceMotion ? .opacity : .move(edge: .leading))
                    }
                }
            }
        }
        // The deck's own grey, the same in every room; the private room is
        // told it is dark below, and so takes the dark grey whatever the
        // phone's appearance.
        .background {
            Palette.deck
                .ignoresSafeArea()
                .animation(Motion.glide, value: showingPrivate)
        }
        .environment(\.colorScheme, showingPrivate ? .dark : colorScheme)
        .pinQuestions($asking, browser: browser)
        .modifier(TabRename(tab: $renaming))
        .sheet(isPresented: $managingSpaces) { SpacesSheet(browser: browser) }
        .sheet(isPresented: $showingSettings) { SettingsSheet(settings: browser.settings, browser: browser) }
        .onChange(of: shown, initial: true) { _, ids in
            if searchWords.isEmpty && ids != path { path = ids }
            if let opening, opening == ids.last {
                self.opening = nil
                withAnimation(Motion.land) { travel.amount = 0 }
            } else {
                opening = nil
                closingStack = nil
                travel.amount = 0
            }
            director.groupID = levels.last?.device == nil ? levels.last?.group?.id : nil
        }
        .onDisappear { director.groupID = nil }
        // Each selection has already chosen its front card. Changing it
        // here would start a second scroll during the room slide.
        .onChange(of: showingPrivate) { path = []; positions = [:] }
        .onChange(of: focus) { positions[rootID] = nil }
    }

    private func roomContents(_ levels: [DeckItem]) -> some View {
        ZStack {
            if levels.first?.children.isEmpty ?? true {
                emptyRoom.allowsHitTesting(director.resting)
            } else if let level = levels.last {
                deckView(level, levels: levels)
                    .accessibilityAction(.escape) { pop() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoomBounds())
    }

    /// The next card can extend past the screen. Keep it in its own
    /// room as the two slide past, leaving the page free to zoom over
    /// the header and the bottom bar.
    nonisolated private struct RoomBounds: Shape {
        func path(in rect: CGRect) -> Path {
            Path(rect.insetBy(dx: 0, dy: -rect.height))
        }
    }

    /// Entering a device starts all its pages, including groups. Opening a
    /// group or moving a card does not change the queue.
    private func devicePages(_ levels: [DeckItem]) -> [RemotePicture] {
        guard phase == .active, !showingPrivate, searchWords.isEmpty else { return [] }
        guard let stack = levels.dropFirst().first, let device = stack.device else {
            // The closed deck can use pictures already on this phone.
            // Visiting a site still requires entering its device stack.
            return levels.first?.children.filter { $0.device != nil }.flatMap { item in
                ([item] + item.backPages).compactMap { $0.frontPage.preview }
            } ?? []
        }
        guard director.resting else { return [] }
        let pages = stack.pages
        let front = pages.firstIndex { $0.remote?.page == device.frontPage } ?? 0
        return pages.indices.sorted { abs($0 - front) < abs($1 - front) }.compactMap { pages[$0].preview }
    }

    private func remoteItem(_ offer: Elsewhere.Offer) -> DeckItem {
        let page = offer.page
        let id = remoteIDs.id(offer.device, "page", page.url, page.space?.uuidString ?? "")
        let icon = SiteIcons.shared.knownIcon(for: page.address)
        let request = RemotePicture(page, browser: browser)
        let name = searchWords.isEmpty ? page.shownTitle : "\(offer.deviceName) · \(page.shownTitle)"
        return DeckItem(id: id, title: name, icon: icon, picture: request.flatMap(remotePictures.image(for:)),
                        accent: icon.flatMap(SiteIcons.shared.accent(of:)).map(UIColor.init),
                        letter: page.address?.host().map { String(Address.withoutWWW($0).prefix(1)).uppercased() },
                        isPrivate: false, isLoading: false, band: nil, remote: offer,
                        preview: request,
                        space: page.space.flatMap { browser.library.space($0)?.name })
    }

    private struct PreviewQueue: Equatable {
        let pages: [RemotePicture]
        let device: String?
    }

    private func stack(_ id: UUID, name: String, children: [DeckItem], group: DeviceTabs.Group? = nil,
                       device: DeviceTabs? = nil) -> DeckItem {
        var item = DeckItem.stack(id, name: name, children: children, group: group, device: device)
        item.slots = StackSlots(children.map(\.id), front: initialCard(in: item))
        return item
    }

    private func remoteStacks() -> [DeckItem] {
        browser.elsewhere.filter(\.hasTabs).map { device in
            let sections = Elsewhere.byGroup(device.tabs, groups: device.groups)
            let children = sections.flatMap { section -> [DeckItem] in
                let pages = section.pages.map { remoteItem(Elsewhere.Offer(device: device, page: $0)) }
                guard let group = section.group else { return pages }
                return [stack(remoteIDs.id(device.device, "group", group.id.uuidString), name: group.name,
                               children: pages, group: group, device: device)]
            }
            return stack(remoteIDs.id(device.device), name: device.name, children: children, device: device)
        }
    }

    private func pinnedCard(_ pin: ShownPin) -> DeckItem {
        var item = card(pin.tab, title: pin.def.label)
        item.pin = pin
        return item
    }

    private func rootCards(_ tabs: [Tab], pins: DeckPins) -> [DeckItem] {
        let local = items(tabs)
        if showingPrivate { return local }
        if !searchWords.isEmpty {
            let matches = pins.matching(searchWords)
            return local + browser.remoteMatches(searchWords).map(remoteItem) + matches.map(pinnedCard)
        }
        let grouped = Dictionary(grouping: local, by: { $0.group?.id })
        var used = Set<UUID>()
        let roots = local.compactMap { item -> DeckItem? in
            guard let group = item.group else { return item }
            guard used.insert(group.id).inserted else { return nil }
            return stack(group.id, name: group.name, children: grouped[group.id] ?? [], group: group)
        }
        var result = roots + remoteStacks()
        for place in pins.rows {
            switch place {
            case .pin(let pin): result.append(pinnedCard(pin))
            case .folder(let folder, let members):
                var stack = self.stack(folder.id, name: folder.name, children: members.map(pinnedCard))
                stack.folder = folder
                stack.icon = UIImage(systemName: "folder.fill")
                result.append(stack)
            }
        }
        if !pins.squares.isEmpty {
            let shortcuts = DeckShortcuts(browser: browser, pins: pins.squares, asking: $asking) { leave($0, 0) }
            result.append(DeckItem(id: squaresID, title: "Shortcuts", icon: nil, picture: nil, accent: nil,
                                   letter: nil, isPrivate: false, isLoading: false, band: nil, shortcuts: shortcuts))
        }
        return result
    }

    /// Keep the path to the open stack so one deck can place its neighbours.
    private func layers(_ roots: [DeckItem]) -> [DeckItem] {
        var levels = [DeckItem.stack(rootID, name: browser.settings.usesSpaces ? browser.library.space(browser.spaceID)?.name ?? "Tabs" : "Tabs", children: roots)]
        for id in path {
            guard let stack = levels.last?.children.first(where: { $0.id == id && $0.isStack }) else { break }
            levels.append(stack)
        }
        return levels
    }

    private func expand(_ id: UUID) {
        guard director.resting, path.count < 2, opening == nil, closingStack == nil else { return }
        positions[path.last ?? rootID] = id
        // The tapped stack may only be peeking in from an edge.
        // Preserve its exact offset for both ends of the gesture.
        opening = id
        travel.amount = 1
        path.append(id)
    }

    private func rememberFront() {
        if let id = path.last, let front = stacks.front[id] { positions[id] = front }
    }

    private func pop() {
        guard let id = path.last, closingStack == nil else { return }
        rememberFront()
        let ticket = UUID()
        closingStack = ticket
        withAnimation(Motion.land, completionCriteria: .logicallyComplete) {
            travel.amount = 1
        } completion: {
            guard closingStack == ticket, path.last == id else { return }
            closingStack = nil
            travel.amount = 0
            path.removeLast()
        }
    }

    private func returning(_ gesture: CardView.Pull) {
        switch gesture {
        case .began:
            // A finger can catch either spring before it settles. Continue
            // from the frame on screen, rather than the spring's destination.
            closingStack = nil
            rememberFront()
            stacks.pullStart = stacks.visibleFold
        case .moved(let dy): travel.amount = min(1, max(0, stacks.pullStart + dy / 230))
        case .ended(let speed):
            if speed > 680 || (speed > -480 && travel.amount > 0.42) { pop() }
            else { withAnimation(Motion.land) { travel.amount = 0 } }
        }
    }

    private func deckView(_ level: DeckItem, levels: [DeckItem]) -> some View {
        let depth = levels.count - 1
        let cards = level.children
        let wanted = initialCard(in: level)
        let back: ((CardView.Pull) -> Void)? = depth > 0 ? { gesture in returning(gesture) } : nil
        let pick: (UUID, CGFloat) -> Void = { id, speed in
            guard let item = cards.first(where: { $0.id == id }) else { return }
            if item.isStack { expand(id) }
            else if let pin = item.pin, pin.tab.browser === browser { leave(pin.tab, speed) }
            else if let offer = item.remote { browser.open(offer); leave(nil, 0) }
            else if let tab = room.first(where: { $0.id == id }) { leave(tab, speed) }
        }
        let menu: (UUID) -> [TabAction] = { id in
            guard let item = cards.first(where: { $0.id == id }) else { return [] }
            return actions(item)
        }
        // Only fly out a card removed now. While a decision is pending,
        // settle it back so Cancel leaves the deck as it was.
        let remove: (UUID) -> Bool = { id in
            guard let item = cards.first(where: { $0.id == id }), !item.isStack else { return false }
            if let offer = item.remote {
                guard let device = browser.elsewhere.first(where: { $0.device == offer.device }),
                      let sync = browser.sync else { return false }
                sync.close(offer.page, on: device)
                return !browser.elsewhere.contains { $0.device == offer.device && $0.tabs.contains(offer.page) }
            }
            if let pin = item.pin {
                guard pin.tab.browser === browser, pin.tab.pin == pin.id else { return false }
                if pin.tab.restsAtHome {
                    deletingPin = pin
                    return false
                }
                browser.closeWithUndo(pin.tab)
                return true
            }
            guard let tab = room.first(where: { $0.id == id }) else { return false }
            close(tab)
            return true
        }
        return DeckView(items: cards, front: wanted, jump: jump, director: director,
                        levels: levels, stacks: stacks, back: back, drop: drop,
                        open: pick, menu: menu, close: remove)
            .overlay {
                if level.folder != nil && cards.isEmpty {
                    ContentUnavailableView("Empty Folder", systemImage: "folder",
                                           description: Text("Hold a pinned tab and choose Move to Folder."))
                }
            }
    }

    private func initialCard(in level: DeckItem) -> UUID? {
        let cards = level.children
        if let last = positions[level.id], cards.contains(where: { $0.id == last }) { return last }
        if let page = level.device?.frontPage,
           let found = cards.first(where: { $0.remote?.page == page || $0.children.contains { $0.remote?.page == page } }) {
            return found.id
        }
        if let focus, let found = cards.first(where: { $0.id == focus || $0.children.contains { $0.id == focus } }) {
            return found.id
        }
        if let focus, cards.last?.shortcuts?.pins.contains(where: { $0.tab.id == focus }) == true { return squaresID }
        if level.id == rootID, let last = cards.last(where: { $0.isOrdinary }) { return last.id }
        return cards.first?.id
    }

    private func drop(_ source: UUID, on destination: DeckDestination) {
        guard !showingPrivate else { return }
        switch destination {
        case .device(let device):
            browser.sendFromDeck(source, to: device)
        case .folder(let folder):
            if browser.fileFromDeck(source, into: folder) {
                positions[folder] = source
                if path.isEmpty { jumpTo(folder) }
            }
        case .local(let target):
            combine(source, target)
        }
    }

    private func combine(_ source: UUID, _ target: UUID) {
        guard !showingPrivate, let tab = browser.looseTabs.first(where: { $0.id == source }) else { return }
        if let group = browser.members(of: target).first?.group {
            browser.assign(group, to: [tab])
            focus = group.id
        } else if let other = browser.looseTabs.first(where: { $0.id == target }), other !== tab {
            if let group = other.group {
                browser.assign(group, to: [tab])
            } else {
                edit(nil, tabs: [other, tab])
            }
        }
    }

    private func edit(_ group: DeviceTabs.Group?, tabs: [Tab]) {
        groupName = group?.name ?? ""
        editing = GroupEdit(group: group, tabs: tabs)
    }

    private func pinActions(_ pin: ShownPin) -> [TabAction] {
        let tab = pin.tab
        let def = pin.def
        var list: [TabAction] = []
        if let home = def.homeURL {
            list.append(TabAction("Open in New Tab", "plus.square.on.square") {
                leave(browser.newTab(url: home), 0)
            })
        }
        if pin.wandered {
            list.append(TabAction("Back to Pinned Page", "house") { browser.goHome(tab) })
            if Continuity.page(tab.url) != nil {
                list.append(TabAction("Replace Pinned Page with Current URL", "house.and.flag") { browser.setHome(tab) })
            }
            list.append(TabAction("Open as New Tab", "arrow.up.forward") {
                browser.select(tab)
                browser.openAsNewTab(tab)
                leave(browser.active, 0)
            })
        }
        list.append(TabAction("Rename…", "pencil") { asking = .rename(tab) })
        list.append(TabAction(def.listed == true ? "Show as Square" : "Show as Row", "square.grid.2x2") {
            browser.editPin(tab) {
                $0.listed = def.listed == true ? nil : true
                $0.group = nil
            }
        })
        if browser.canFile(tab) {
            list.append(TabAction("New Folder…", "folder.badge.plus") { asking = .newFolder(holding: tab) })
            let folders = browser.pins.folders(in: browser.spaceID).filter { $0.id != def.group }
            if !folders.isEmpty {
                list.append(TabAction("Move to Folder", "folder", choices: folders.map { folder in
                    TabAction(folder.name, "folder") { browser.file(tab, into: folder.id) }
                }))
            }
            if def.group != nil {
                list.append(TabAction("Remove from Folder", "folder.badge.minus") { browser.file(tab, into: nil) })
            }
        }
        if browser.settings.usesSpaces {
            list.append(TabAction(pin.shared ? "Only in This Space" : "Keep in Every Space", "square.on.square") {
                if pin.shared { browser.keepHere(tab) } else { browser.showEverywhere(tab) }
            })
        }
        if tab.restsAtHome {
            list.append(TabAction("Delete Pin…", "trash", destructive: true) { deletingPin = pin })
        } else {
            list.append(TabAction("Close Tab", "xmark") { browser.closeWithUndo(tab) })
        }
        list.append(TabAction("Unpin", "pin.slash") { browser.unpin(tab) })
        return list
    }

    private func actions(_ item: DeckItem) -> [TabAction] {
        if let folder = item.folder {
            var list: [TabAction] = []
            list.append(TabAction("Open Stack", "rectangle.stack") { expand(item.id) })
            list.append(TabAction("Rename…", "pencil") { asking = .renameFolder(folder) })
            list.append(TabAction("Delete Folder", "folder.badge.minus", destructive: true) { browser.deleteFolder(folder.id) })
            return list
        }
        if let pin = item.pin { return pinActions(pin) }
        if let offer = item.remote {
            var list = [TabAction("Open Here", "arrow.up.forward") { browser.open(offer); leave(nil, 0) }]
            list.append(TabAction("Open in New Tab", "plus.square.on.square") {
                browser.openCopy(offer.page, from: offer.deviceName)
                leave(nil, 0)
            })
            if let url = offer.page.address {
                list.append(TabAction("Copy Link", "doc.on.doc") { UIPasteboard.general.url = url })
                list.append(TabAction("Share", "square.and.arrow.up") { ShareSheet.present(url) })
            }
            list.append(TabAction("Close Tab on \(offer.deviceName)", "xmark", destructive: true) { closing = offer })
            return list
        }
        if !item.children.isEmpty {
            var list = [TabAction("Open Stack", "rectangle.stack") { expand(item.id) }]
            if let device = item.device {
                if let group = item.group {
                    list.append(TabAction("Open All in Tab Group", "rectangle.stack.badge.plus") {
                        browser.importGroup(group, from: device)
                        leave(nil, 0)
                    })
                } else {
                    list.append(TabAction("Open All Here", "square.stack") {
                        browser.openAllHere(device)
                        if path.last == item.id { pop() }
                    })
                }
                list.append(TabAction("Refresh Tabs", "arrow.clockwise") { browser.sync?.refresh() })
            } else if var group = item.group {
                list.append(TabAction("Rename Group…", "pencil") { edit(group, tabs: []) })
                list.append(TabAction("Colour", "paintpalette", choices: StackTint.allCases.map { tint in
                    TabAction(tint.rawValue.capitalized, group.colour == tint.rawValue ? "checkmark" : "circle") {
                        group.colour = tint.rawValue
                        browser.assign(group, to: browser.members(of: group.id))
                    }
                }))
                list.append(TabAction("Ungroup", "rectangle.split.3x1") {
                    browser.assign(nil, to: browser.members(of: group.id))
                })
                list.append(TabAction("Close Group…", "xmark", destructive: true) { closingGroup = group })
            }
            return list
        }
        guard let tab = room.first(where: { $0.id == item.id }) else { return [] }
        var list = browser.tabActions(tab, rename: { renaming = tab }, closeTab: { close(tab) })
        guard !tab.isPrivate else { return list }
        let folders = browser.pins.folders(in: browser.spaceID)
        if browser.canPin(tab), !folders.isEmpty {
            list.insert(TabAction("Pin in Folder", "folder", choices: folders.map { folder in
                TabAction(folder.name, "folder") { drop(tab.id, on: .folder(folder.id)) }
            }), at: 0)
        }
        var seen = Set<UUID>()
        var choices = [TabAction("New Group…", "plus") { edit(nil, tabs: [tab]) }]
        for group in browser.looseTabs.compactMap(\.group) where group.id != tab.group?.id && seen.insert(group.id).inserted {
            choices.append(TabAction(group.name, "rectangle.stack") {
                guard let current = browser.members(of: group.id).first?.group else { return }
                browser.assign(current, to: [tab])
            })
        }
        if tab.group != nil { choices.append(TabAction("Remove from Group", "minus") { browser.assign(nil, to: [tab]) }) }
        list.insert(TabAction("Move to Group", "rectangle.stack", choices: choices), at: 0)
        return list
    }

    // MARK: - the room's head

    /// The rooms, to switch between, and the More menu: the room says
    /// itself, so there is no title over it, and no count.
    private func jumpTo(_ id: UUID) {
        positions[rootID] = nil
        focus = id
        jump += 1
    }

    private func header(_ pins: DeckPins, levels: [DeckItem]) -> some View {
        let current = levels.count > 1 ? levels.last : nil
        let previous = levels.dropLast().last
        return OverviewHeader(current: current, previous: previous, stacks: stacks, back: pop) {
            ViewThatFits(in: .horizontal) {
                rooms.fixedSize(horizontal: true, vertical: false)
                ScrollView(.horizontal) { rooms }.scrollIndicators(.hidden)
            }
        } shortcut: {
            if !pins.squares.isEmpty && searchWords.isEmpty {
                Button { jumpTo(squaresID) } label: {
                    Image(systemName: "square.grid.2x2")
                        .font(.body.weight(.medium))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Pinned shortcuts")
                .accessibilityIdentifier("deck-shortcuts")
            } else if !showingPrivate && searchWords.isEmpty, let first = browser.elsewhere.first(where: \.hasTabs) {
                Button {
                    jumpTo(remoteIDs.id(first.device))
                } label: {
                    Image(systemName: "laptopcomputer.and.iphone")
                        .font(.body.weight(.medium))
                        .frame(width: Self.moreSize, height: Self.moreSize)
                }
                .accessibilityLabel("Other Devices")
                .accessibilityIdentifier("other-devices")
            }
        } menu: {
            more(current)
        }
    }

    /// What the deck does less often than walking and closing: what was
    /// closed a moment ago, closing the room's
    /// every tab, and Settings.
    private func more(_ current: DeckItem?) -> some View {
        Menu {
            if let current {
                ForEach(actions(current).filter { $0.title != "Open Stack" }) { action in
                    if action.choices.isEmpty { action.button }
                    else { Menu(action.title) { ForEach(action.choices) { $0.button } } }
                }
            } else {
                mainActions
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: Self.moreSize, height: Self.moreSize)
                .contentShape(Circle())
        }
        .confirmationDialog(closeAllTitle, isPresented: $confirmingCloseAll, titleVisibility: .visible) {
            Button(room.count == 1 ? "Close Tab" : "Close \(room.count) Tabs", role: .destructive) { closeAll() }
                .accessibilityIdentifier("close-all-confirm")
        } message: {
            if showingPrivate {
                Text("Private tabs can't be reopened.")
            } else if hasPins {
                Text("Pinned tabs stay.")
            }
        }
        .accessibilityLabel(current == nil ? "More" : "Stack actions")
        .accessibilityIdentifier(current == nil ? "tabs-more" : "stack-menu")
        .accessibilityShowsLargeContentViewer { Label(current == nil ? "More" : "Stack actions", systemImage: "ellipsis") }
    }

    @ViewBuilder private var mainActions: some View {
        Group {
            if !showingPrivate {
                if searchWords.isEmpty, let first = browser.elsewhere.first(where: \.hasTabs) {
                    Button("Other Devices", systemImage: "laptopcomputer.and.iphone") { jumpTo(remoteIDs.id(first.device)) }
                }
                let closed = recentlyClosed
                // An empty submenu would be left out of the menu; shown off,
                // it keeps its place.
                if closed.isEmpty {
                    Button("Recently Closed", systemImage: "clock.arrow.circlepath") {}
                        .disabled(true)
                } else {
                    Menu("Recently Closed", systemImage: "clock.arrow.circlepath") {
                        ForEach(Array(closed.enumerated()), id: \.offset) { _, page in
                            Button(Self.name(page.title, URL(string: page.url)) ?? page.url) { bringBack(page) }
                        }
                    }
                }
            }
            // Not while a search narrows the deck: it would close more than
            // the cards in sight.
            Button("Close All Tabs", systemImage: "xmark.square", role: .destructive) { confirmingCloseAll = true }
                .disabled(room.isEmpty || !searchWords.isEmpty)
                .accessibilityIdentifier("close-all-tabs")
            Divider()
            Button("Settings", systemImage: "gear") { showingSettings = true }
                .accessibilityIdentifier("tabs-settings")
        }
    }

    private static let moreSize: CGFloat = 44

    /// The last twelve pages closed here, excluding pages already open.
    private var recentlyClosed: [Browser.Session.Closed] {
        var seen = Set(room.compactMap { $0.url.map(History.identity(for:)) })
        return (browser.closedHere[browser.spaceID] ?? []).reversed().filter { page in
            guard page.space == browser.spaceID, let url = URL(string: page.url) else { return false }
            return seen.insert(History.identity(for: url)).inserted
        }
    }

    /// What a page is called: its title, else its address made readable;
    /// nil with neither.
    private static func name(_ title: String, _ url: URL?) -> String? {
        title.isEmpty ? url.map(Address.pretty) : title
    }

    private var closeAllTitle: String {
        switch (room.count == 1, showingPrivate) {
        case (true, false): "Close this tab?"
        case (true, true): "Close this private tab?"
        case (false, false): "Close all \(room.count) tabs?"
        case (false, true): "Close all \(room.count) private tabs?"
        }
    }

    // MARK: - closing, and bringing back

    /// Closed, it offers itself back for a moment: Reopen on the toast.
    private func close(_ tab: Tab) {
        if let resting = browser.putAwayIfGrouped(tab) {
            // The replacement has a fresh ID. Keep the same slot under the
            // finger instead of jumping to the first page of the group.
            if let group = resting.group, path.last == group.id {
                positions[group.id] = resting.id
            }
            focus = resting.id
            return
        }
        let ids = deck.map(\.id)
        if let url = tab.url, let at = ids.firstIndex(of: tab.id) {
            let thrown = Thrown(title: Self.name(tab.displayTitle, url) ?? url.absoluteString,
                                nickname: tab.nickname, url: url,
                                owner: tab.owner, after: at > 0 ? ids[at - 1] : nil, group: tab.group)
            browser.announce(tab.isPrivate ? "Private tab closed" : "Closed “\(thrown.title)”", symbol: "xmark",
                             action: Toast.Action("Reopen", identifier: Self.reopenID) { reopen(thrown) },
                             key: Browser.reopenKey(url, owner: tab.owner))
        }
        withAnimation(Motion.closeUp) { browser.close(tab) }
        Feel.tick.play()
    }

    /// Every tab in the room gone, its pins kept, and the browser back on
    /// whichever is in front after, as when the last card is thrown: a pin
    /// of the space, else an empty tab; from the private room, the space's.
    private func closeAll() {
        Feel.tick.play()
        browser.closeAll(private: showingPrivate)
        leave(nil, 0)
    }

    /// A page from Recently Closed, back in the deck at the front.
    private func bringBack(_ page: Browser.Session.Closed) {
        guard let url = URL(string: page.url) else { return }
        Feel.tick.play()
        // The toast's Reopen for this same page would bring it back a second
        // time; one for another page, a private one perhaps, stays.
        if let key = Browser.reopenKey(url, owner: .space(browser.spaceID)), browser.toasts.current?.key == key {
            browser.toasts.dismiss()
        }
        withAnimation(Motion.closeUp) {
            focus = browser.reopenRecent(url).id
        }
    }

    private static let reopenID = "reopen-tab"

    private func reopen(_ thrown: Thrown) {
        withAnimation(Motion.closeUp) {
            guard let back = browser.reopenCard(thrown.url, owner: thrown.owner, after: thrown.after) else { return }
            browser.restoreGroup(thrown.group, to: back)
            back.nickname = thrown.nickname
            browser.tabChanged(back)
            showingPrivate = back.isPrivate
            focus = back.id
        }
    }

    // MARK: - nothing here yet

    private var emptyRoom: some View {
        VStack(spacing: 16) {
            // A space's icon wears its colour, as everywhere it is shown;
            // private, and a space with none, are grey.
            let tint = browser.settings.usesSpaces && !showingPrivate ? browser.space.tint : nil
            Image(systemName: showingPrivate ? "eye.slash" : browser.space.symbol)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(tint ?? Palette.muted)
                .frame(width: 84, height: 84)
                .glassEffect(.regular, in: .circle)
            VStack(spacing: 6) {
                Text(showingPrivate ? "Nothing private open" : "Nothing open here").font(.title3.weight(.semibold))
                Text(showingPrivate
                     ? "A private tab keeps no history and its own cookies, gone when it closes."
                     : "Every tab you open in this room gathers here.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 32)
            // As the bar's +: a new tab with the field up to type in.
            CapsuleButton(action: newTab) {
                Label(showingPrivate ? "New Private Tab" : "New Tab", systemImage: "plus")
            }
            .accessibilityIdentifier("empty-new-tab")
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - the cards

    /// What each card shows (DeckItem): the page as it last showed, or what
    /// stands in for it.
    private func items(_ cards: [Tab]) -> [DeckItem] {
        cards.map { card($0) }
    }

    private func card(_ tab: Tab, title: String? = nil) -> DeckItem {
        let icon = SiteIcons.shared.icon(for: tab.url)
        let title = title ?? Self.name(tab.displayTitle, tab.url) ?? "New Tab"
        let accent = icon.flatMap(SiteIcons.shared.accent(of:)).map(UIColor.init)
        return DeckItem(id: tab.id, title: title, icon: icon, picture: tab.snapshot, accent: accent,
                        letter: tab.url.map { String(Address.pretty($0).prefix(1)).uppercased() },
                        isPrivate: tab.isPrivate, isLoading: tab.isLoading,
                        band: tab.url == nil ? nil : tab.behindClock, group: tab.group, address: tab.url, putAway: tab.putAway)
    }

    /// Tap to enter a space, hold any chip to manage spaces.
    private var rooms: some View {
        HStack(spacing: 4) {
            if browser.settings.usesSpaces {
                ForEach(browser.spaces) { space in
                    let on = !showingPrivate && space.id == browser.spaceID
                    chip(space.name, symbol: space.symbol, tint: space.tint, on: on, named: on,
                         id: on ? "space-switcher" : "room-\(space.id.uuidString)",
                         label: on ? "Space: \(space.name)" : space.name) {
                        showingPrivate = false
                        browser.enter(space.id)
                        focus = browser.activeID
                    }
                    .contextMenu {
                        Button("Manage Spaces…", systemImage: "square.grid.2x2") { managingSpaces = true }
                    }
                }
            } else {
                chip("Tabs", symbol: "square.on.square", tint: nil, on: !showingPrivate, named: true, id: "room-tabs") {
                    showingPrivate = false
                    focus = browser.activeID
                }
            }
            chip("Private", symbol: "eye.slash", tint: nil, on: showingPrivate,
                 named: !browser.settings.usesSpaces || showingPrivate, id: "room-private") {
                showingPrivate = true
                focus = room.last?.id
            }
        }
        .padding(2)
    }

    /// A room to pick. The one shown is lit in the grey of a selection,
    /// never a colour: a space's colour is on its icon alone, which says
    /// which space it is. The lit capsule is one, sliding to the room
    /// picked, so the eye follows it there.
    private func chip(_ title: String, symbol: String, tint: Color?, on: Bool, named: Bool, id: String,
                      label: String? = nil, pick: @escaping () -> Void) -> some View {
        Button {
            Feel.tick.play()
            withAnimation(Motion.glide) { pick() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(tint ?? (on ? Palette.ink : Palette.muted))
                if named { Text(title).lineLimit(1) }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(on ? Palette.ink : Palette.muted)
            .padding(.horizontal, named ? 14 : 12)
            .frame(height: Self.chipHeight)
            .background {
                if on {
                    Capsule().fill(Palette.selection)
                        .matchedGeometryEffect(id: "selected-room", in: roomSpace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
        // Capped with the rest of the deck's head: held, it shows large.
        .accessibilityShowsLargeContentViewer { Label(label ?? title, systemImage: symbol) }
    }

    /// A room's chip, as tall as the More button beside it less the room
    /// row's own padding.
    private static let chipHeight: CGFloat = 40
}

// MARK: - the deck

/// What a card shows, worked out where SwiftUI watches it, so a site's icon
/// or a page's picture arriving reaches the deck: its name and icon, the
/// page as it last showed, and, until there is a picture, what stands in
/// for it — the icon's colour and the site's letter.
private struct DeckItem: Identifiable {
    let id: Tab.ID
    let title: String
    var icon: UIImage?
    let picture: UIImage?
    let accent: UIColor?
    /// The site's first letter; nil for a tab with no page.
    let letter: String?
    let isPrivate: Bool
    /// Its page is on its way: a turning ring in place of its icon.
    let isLoading: Bool
    /// The live colour behind the clock as the page grows out of its card.
    let band: UIColor?
    var group: DeviceTabs.Group?
    var address: URL?
    var remote: Elsewhere.Offer?
    var preview: RemotePicture?
    var space: String?
    var device: DeviceTabs?
    var children: [DeckItem] = []
    var pageCount = 0
    var slots = StackSlots([], front: nil)
    var backPages: [DeckItem] {
        slots.backs.compactMap { id in children.first { $0.id == id } }
    }
    var putAway = false
    var pin: ShownPin?
    var folder: PinFolder?
    var shortcuts: DeckShortcuts?

    var destination: DeckDestination? {
        if let folder { return .folder(folder.id) }
        if let device, group == nil { return .device(device.device) }
        return isOrdinary && !isPrivate ? .local(id) : nil
    }

    var isOrdinary: Bool { device == nil && remote == nil && pin == nil && folder == nil && shortcuts == nil }
    var isStack: Bool { folder != nil || !children.isEmpty }

    static func stack(_ id: UUID, name: String, children: [DeckItem], group: DeviceTabs.Group? = nil,
                      device: DeviceTabs? = nil) -> DeckItem {
        let symbol = group == nil ? device?.kind.symbol : nil
        return DeckItem(id: id, title: name, icon: UIImage(systemName: symbol ?? "rectangle.stack.fill"),
                        picture: nil, accent: nil, letter: nil, isPrivate: false, isLoading: false, band: nil,
                        group: group, device: device, children: children,
                        pageCount: children.reduce(0) { $0 + ($1.isStack ? $1.pageCount : 1) })
    }

    var pages: [DeckItem] { children.flatMap { $0.children.isEmpty ? [$0] : $0.children } }
    var frontPage: DeckItem {
        guard let id = slots.front, let child = children.first(where: { $0.id == id }) else { return self }
        return child.frontPage
    }
}

/// Only StackSurface watches the drag. Moving a finger must not rebuild the
/// tab models, the pin grid, or the preview queue.
@Observable private final class StackTravel {
    var amount: CGFloat = 0
}

private final class StackPositions {
    var visibleFold: CGFloat = 0
    var pullStart: CGFloat = 0
    var frames: [UUID: CGRect] = [:]
    var offsets: [UUID: CGFloat] = [:]
    var front: [UUID: UUID] = [:]
}

private extension EnvironmentValues {
    @Entry var stackFold: CGFloat = 0
}

private struct StackSurface<Content: View>: View {
    let travel: StackTravel
    @ViewBuilder let content: Content

    var body: some View {
        content.modifier(StackFold(amount: travel.amount))
    }
}

private struct StackFold: ViewModifier, Animatable {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func body(content: Content) -> some View {
        content.environment(\.stackFold, min(1, max(0, amount)))
    }
}

/// Keep the room picker laid out at its natural width behind the shrinking
/// capsule. Its contents never need to rearrange around the back button.
private struct RoomCapsule: Layout {
    let depth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = subviews.first?.sizeThatFits(proposal).width ?? 44
        return CGSize(width: width + (44 - width) * depth, height: 44)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
    }
}

/// The room control and Back share one piece of glass. The menu stays in
/// place while the shortcut retreats into it. The name travels between its
/// actual card label and the header, including when opening from an edge.
private struct OverviewHeader<Rooms: View, Shortcut: View, Menu: View>: View {
    let current: DeckItem?
    let previous: DeckItem?
    let stacks: StackPositions
    let back: () -> Void
    @ViewBuilder let rooms: Rooms
    @ViewBuilder let shortcut: Shortcut
    @ViewBuilder let menu: Menu
    @Environment(\.stackFold) private var fold
    @Namespace private var glass

    var body: some View {
        let nested = previous?.device != nil
        let depth: CGFloat = current == nil ? 0 : nested ? 1 : 1 - fold
        let move = Motion.reduced ? 0 : depth
        GlassEffectContainer(spacing: Metrics.barGap) {
            HStack(spacing: Metrics.barGap) {
                RoomCapsule(depth: Motion.reduced ? (current == nil ? 0 : 1) : move) {
                    rooms
                        .opacity(max(0, 1 - depth * 2.5))
                        .allowsHitTesting(current == nil)
                        .accessibilityHidden(current != nil)
                }
                .clipped()
                .glassEffect(.regular, in: .capsule)
                .glassEffectID("rooms", in: glass)
                Spacer(minLength: 0)
                shortcut
                    .opacity(max(0, 1 - depth * 2.5))
                    .scaleEffect(1 - 0.35 * move)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .glassEffectID("shortcut", in: glass)
                    .offset(x: move * (44 + Metrics.barGap))
                    .allowsHitTesting(current == nil)
                    .accessibilityHidden(current != nil)
                Color.clear.frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .glassEffectID("more", in: glass)
                    .accessibilityHidden(true)
            }
        }
        .frame(height: 44)
        // Glass can assign the whole header to its only accessible button.
        // Keep both actions over their glass, each with its own tap area.
        .overlay(alignment: .trailing) { menu }
        .overlay(alignment: .leading) {
            Button(action: back) {
                Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Circle())
            }
            .frame(width: 44, height: 44)
            .opacity(max(0, min(1, depth * 2 - 0.5)))
            .allowsHitTesting(current != nil)
            .accessibilityHidden(current == nil)
            .accessibilityLabel("Back to \(previous?.title ?? "Tabs")")
            .accessibilityIdentifier("stack-back")
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 6)
        .overlay(alignment: .topLeading) {
            if let current {
                GeometryReader { proxy in
                    if nested, let previous {
                        caption(previous, in: proxy.size, progress: 1)
                            .opacity(fold)
                            .accessibilityHidden(true)
                    }
                    caption(current, in: proxy.size, progress: 1 - fold)
                }
                .allowsHitTesting(false)
            }
        }
        .tint(Palette.ink)
    }

    private func caption(_ item: DeckItem, in size: CGSize, progress: CGFloat) -> some View {
        let card = stacks.frames[item.id]
        let end = Metrics.gutter + 54
        let start = card?.minX ?? end
        let y = size.height + (card?.minY ?? 42) - CardDeck.label / 2
        let t = Motion.reduced ? 1 : progress
        // A stack at the edge shows only its icon. Its name must clear
        // the next card's label before they reach the same row.
        let away = stacks.offsets[item.id] ?? 0
        let named = StackLayout.nameOpacity(away)
        let x = start + (end - start) * t
        let scale = 0.765 + 0.235 * t
        let tint = StackTint(rawValue: item.folder?.colour ?? item.group?.colour ?? "") ?? .stone
        let span = max(1, size.width - end - Metrics.gutter - 52)
        return HStack(spacing: 6) {
            if let icon = item.icon {
                Image(uiImage: icon).renderingMode(.template).resizable().scaledToFit()
                    .frame(width: 18 / scale, height: 18 / scale)
                    .foregroundStyle(tint.color)
            }
            HStack(spacing: 6) {
                Text(item.title).lineLimit(1)
                Text("· \(item.pageCount)").foregroundStyle(.secondary).fixedSize()
            }
            .opacity(max(named, min(1, (t - 0.24) / 0.36)))
        }
        .font(.headline)
        .foregroundStyle(Palette.ink)
        .frame(width: span, height: 30, alignment: .leading)
        .scaleEffect(scale, anchor: .leading)
        .offset(x: x, y: y + (28 - y) * t - 15)
        .opacity(Motion.reduced ? progress : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue("\(item.pageCount) tabs")
        .accessibilityAddTraits(.isHeader)
    }
}

/// Only the visible neighbours of an expanded slot need to travel with it.
private struct StackContext {
    let parent: DeckItem
    let index: Int
    let delta: CGFloat
    let neighbours: [(offset: Int, item: DeckItem)]

    init(parent: DeckItem, index: Int, delta: CGFloat) {
        self.parent = parent
        self.index = index
        self.delta = delta
        let visible = StackLayout.window(count: parent.children.count, standing: CGFloat(index) - delta)
        neighbours = visible.filter { $0 != index }.map { ($0, parent.children[$0]) }
    }
}

/// The deck, as UIKit draws it (CardDeck): SwiftUI hands it the cards and
/// the one to bring to the front, and is told which was opened or thrown.
private struct DeckView: UIViewRepresentable {
    let items: [DeckItem]
    let front: Tab.ID?
    let jump: Int
    let director: DeckDirector
    let levels: [DeckItem]
    let stacks: StackPositions
    @Environment(\.stackFold) private var fold
    private let revision = UUID()
    let back: ((CardView.Pull) -> Void)?
    let drop: (UUID, DeckDestination) -> Void
    /// A card picked: tapped, or pulled down at a speed (DeckDirector's).
    let open: (Tab.ID, CGFloat) -> Void
    let menu: (Tab.ID) -> [TabAction]
    let close: (Tab.ID) -> Bool

    func makeUIView(context: Context) -> CardDeck {
        let deck = CardDeck()
        // The cards' names are chrome, and grow no further than the bar's.
        deck.maximumContentSizeCategory = UIContentSizeCategory(ChromeType.cap)
        return deck
    }

    func updateUIView(_ deck: CardDeck, context: Context) {
        if deck.revision == revision {
            deck.moveFold(to: Motion.reduced ? 0 : fold)
            return
        }
        deck.revision = revision
        deck.stacks = stacks
        deck.open = open
        deck.menu = menu
        deck.close = close
        deck.fold = Motion.reduced ? 0 : fold
        deck.back = back
        deck.drop = drop
        deck.director = director
        // Its cards first, so the zoom it is handed at once finds the
        // page's card there to lend the page to.
        deck.show(items, front: front, jump: jump, levels: levels)
        director.stage = deck
    }

    /// Taken away under a finger pulling a card (the room emptied, another
    /// space): the zoom goes back to the deck rather than wait for a pull
    /// that can't end.
    static func dismantleUIView(_ deck: CardDeck, coordinator: ()) {
        // The incoming room may already be following a new pull by the
        // time the outgoing deck finishes sliding away.
        guard let director = deck.director, director.stage === deck else { return }
        director.stage = nil
        director.dropped()
    }
}

/// The cards, as the iPhone's app switcher moves its apps: a scroll view is
/// the motion — it follows the finger, carries on as it is let go and slows
/// as a scroll does, stops under a touch, gives at either end — and every
/// frame each card is put where its distance from the front says, on one
/// smooth curve: the newer slide on to the right, the next lying over the
/// front card's edge; the older gather in to the left, a sliver of each
/// showing; and the front card moves exactly with the finger. A card swiped
/// up is thrown away, the rest closing up as it goes; one pulled down opens.
///
/// The page zooms into its card as the overview opens, and a card back out
/// to the page as it closes, as part of the same placing, from wherever the
/// zoom is (DeckDirector), a finger moving it or a spring: the card goes
/// between the whole screen and its place, in its own place among the
/// others, its corners easing from the screen's to a card's, its shadow and
/// every name coming in as it settles. The rest come with it as through a
/// camera stepping back from the page: each scaled round where the page's
/// card is going, the further from it a moment later, so they settle one
/// after another; the newer kept clear of the page while it fills the
/// screen.
private final class CardDeck: UIView, UIScrollViewDelegate, DeckStage {
    var open: (Tab.ID, CGFloat) -> Void = { _, _ in }
    var menu: (Tab.ID) -> [TabAction] = { _ in [] }
    var close: (Tab.ID) -> Bool = { _ in false }
    private var context: [StackContext] = []
    private var indices: [UUID: Int] = [:]
    private var visible = Set<UUID>()
    private var pendingContent = Set<UUID>()
    private var changingLevel = false
    private var reorder = false
    var fold: CGFloat = 0
    var level: UUID?
    var slots = StackSlots([], front: nil)
    var stacks: StackPositions?
    var revision: UUID?

    func moveFold(to amount: CGFloat) {
        guard fold != amount else { return }
        fold = amount
        place()
    }
    var back: ((CardView.Pull) -> Void)?
    var drop: (UUID, DeckDestination) -> Void = { _, _ in }
    weak var director: DeckDirector?
    /// Where the page's zoom is, as the director last said: at rest on the
    /// deck until it says otherwise.
    private var zoom = DeckZoom(progress: 1, resting: true)

    private let scroll = DeckScroll()
    private var items: [DeckItem] = []
    private var cards: [Tab.ID: CardView] = [:]
    /// The card last asked to be at the front.
    private var asked: Tab.ID?
    private var lastJump = 0
    /// One to put at the front once the deck has a size to do it in.
    private var pending: Tab.ID?
    /// The card lent the page's picture for the zoom.
    private var lentTo: Tab.ID?
    /// Where the deck stood, in cards, as the finger took it.
    private var dragStart: CGFloat = 0
    /// A slow drag can end between cards. Cancel the pending glide if
    /// another gesture or a programmatic move takes over.
    private var gliding = false

    private var width: CGFloat = 0
    private var height: CGFloat = 0
    private var margin: CGFloat = 0
    private var top: CGFloat = 0
    /// How far a finger goes to move the deck on by a card: as far as the
    /// front card goes to make way for the next, so it stays under the
    /// finger across the whole card, as in iOS.
    private var step: CGFloat { width * 0.875 }

    /// Room above a card for its site's icon and name.
    static let label: CGFloat = 30
    /// The camera: each card a step further from the page's own sets off
    /// this much of the way later, and none later than `lagMost`.
    private static let lagStep: CGFloat = 0.07
    private static let lagMost: CGFloat = 0.24

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.delegate = self
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.alwaysBounceVertical = false
        // Slowing as the app switcher does: a flick carries on by about a
        // card, a hard fling by two or three (measured against it).
        scroll.decelerationRate = UIScrollView.DecelerationRate(rawValue: 0.988)
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.clipsToBounds = false
        scroll.delaysContentTouches = false
        addSubview(scroll)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let screen = window?.windowScene?.screen.bounds.size ?? CGSize(width: 402, height: 874)
        let aspect = screen.width / max(1, screen.height)
        let tall = max(120, bounds.height - Self.label - 24)
        width = min(bounds.width * 0.68, tall * aspect)
        height = width / aspect
        margin = (bounds.width - width) / 2
        top = max(Self.label, (bounds.height - height - Self.label) / 2 + Self.label)
        scroll.frame = bounds
        resize()
        if let pending, let at = index(of: pending) {
            scroll.contentOffset.x = CGFloat(at) * step
            self.pending = nil
        }
        place()
    }

    private func resize() {
        scroll.contentSize = CGSize(width: bounds.width + CGFloat(max(0, items.count - 1)) * step, height: bounds.height)
    }

    private func index(of id: Tab.ID) -> Int? { indices[id] }

    /// The card nearest the front.
    private var frontIndex: Int {
        guard step > 0, !items.isEmpty else { return 0 }
        return min(items.count - 1, max(0, Int((scroll.contentOffset.x / step).rounded())))
    }

    /// The cards as they are now, and the one to bring to the front.
    func show(_ new: [DeckItem], front wanted: Tab.ID?, jump: Int, levels: [DeckItem]) {
        guard let current = levels.last else { return }
        let switched = level != current.id
        let returning = context.last?.parent.id == current.id ? level : nil
        if lastJump != jump { asked = nil; lastJump = jump }
        let before = items.map(\.id)
        let standing = before.indices.contains(frontIndex) ? before[frontIndex] : nil

        // Reuse the actual front view. Its actions now belong to the new
        // role, but its image, corner and shadow stay on screen.
        if switched {
            let old = returning == nil ? current.id : level.flatMap { stacks?.front[$0] }
            let target = returning ?? current.slots.front
            if let old, let target, old != target, let card = cards[old],
               !card.leaving, cards[target] == nil,
               let source = items.first(where: { $0.id == old }),
               let destination = new.first(where: { $0.id == target }),
               source.frontPage.id == destination.frontPage.id {
                cards[old] = nil
                visible.remove(old)
                bind(card, as: target)
                visible.insert(target)
            }
        }

        level = current.id
        slots = current.slots
        items = new
        indices = Dictionary(new.indices.map { (new[$0].id, $0) }, uniquingKeysWith: { first, _ in first })
        context = zip(levels, levels.dropFirst()).compactMap { parent, child in
            guard let index = parent.children.firstIndex(where: { $0.id == child.id }) else { return nil }
            return StackContext(parent: parent, index: index, delta: stacks?.offsets[child.id] ?? 0)
        }
        let retained = Set(indices.keys).union(context.flatMap { $0.neighbours.map { $0.item.id } })
        for (id, card) in cards where !card.leaving && !retained.contains(id) {
            card.removeFromSuperview()
            cards[id] = nil
            visible.remove(id)
        }
        pendingContent = retained
        // The card pulled down gone under the finger: the pull can't end.
        if let hero = zoom.hero, !zoom.resting, !new.contains(where: { $0.id == hero }) { director?.dropped() }
        let changed = before != new.map(\.id)
        reorder = changed || switched

        guard step > 0 else {
            // One asked for that isn't among these (a tab of the space just
            // left), the newest instead, as the deck opens anywhere else.
            pending = wanted.flatMap { id in new.contains { $0.id == id } ? id : nil } ?? new.last?.id
            asked = wanted
            return
        }
        if switched {
            gliding = false
            changingLevel = true
            resize()
            let target = returning ?? wanted
            let at = target.flatMap(index(of:)) ?? 0
            let delta = returning.flatMap { stacks?.offsets[$0] } ?? 0
            scroll.setContentOffset(CGPoint(x: max(0, min(CGFloat(new.count - 1), CGFloat(at) - delta)) * step, y: 0),
                                    animated: false)
            changingLevel = false
            asked = wanted
            place()
            return
        }
        if changed {
            // The card that was at the front stays there; the rest close up
            // round it, or make room: at once while the page is on its way,
            // whose own motion places every card each frame.
            gliding = false
            let at = standing.flatMap(index(of:)) ?? min(frontIndex, new.count - 1)
            let closeUp = {
                self.resize()
                self.scroll.contentOffset.x = CGFloat(max(0, at)) * self.step
                self.place()
            }
            if zoom.resting {
                UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                               options: [.allowUserInteraction, .beginFromCurrentState], animations: closeUp)
            } else {
                closeUp()
            }
        } else {
            place()
        }
        if let wanted, wanted != asked, let at = index(of: wanted), at != frontIndex {
            gliding = false
            scroll.setContentOffset(CGPoint(x: CGFloat(at) * step, y: 0), animated: true)
        }
        asked = wanted
    }

    private func bind(_ card: CardView, as id: Tab.ID) {
        card.id = id
        card.accept = { [weak self] source, destination in self?.drop(source, destination) }
        card.open = { [weak self] in self?.open(id, 0) }
        card.actions = { [weak self] in self?.menu(id) ?? [] }
        card.thrown = { [weak self] in self?.close(id) ?? false }
        card.gone = { [weak self] in self?.cards[id] = nil }
        card.pull = { [weak self] pull in self?.pulled(id, pull) }
        // Tapped only with the deck at rest and still; pulled or thrown
        // with it at rest, a touch stopping it as it slides.
        card.canTap = { [weak self] in
            guard let self else { return false }
            return fold == 0 && !scroll.isDragging && !scroll.isDecelerating && zoom.resting
        }
        card.canMove = { [weak self] in self?.zoom.resting ?? false }
        card.catchingFold = { [weak self] in (self?.fold ?? 0) > 0 }
        cards[id] = card
        if card.superview == nil { scroll.addSubview(card) }
    }

    private func view(for item: DeckItem, interactive: Bool) -> CardView {
        let id = item.id
        let card: CardView
        if let existing = cards[id] {
            card = existing
        } else {
            card = CardView(id: id)
            bind(card, as: id)
            pendingContent.insert(id)
        }
        if pendingContent.remove(id) != nil { card.show(item) }
        if interactive && !card.isUserInteractionEnabled { card.alpha = 1 }
        card.isUserInteractionEnabled = interactive
        if !interactive {
            card.accessibilityIdentifier = nil
            card.accessibilityLabel = nil
        }
        card.accessibilityElementsHidden = !interactive
        card.isAccessibilityElement = interactive && item.shortcuts == nil
        card.isHidden = false
        return card
    }

    /// Every card where its distance from the front puts it, and, while
    /// the page zooms, where the camera following it has got to.
    private func place() {
        guard step > 0, !changingLevel else { return }
        let offset = scroll.contentOffset.x
        let stands = offset / step
        let progress = zoom.progress
        let hero = zoom.hero.flatMap(index(of:))
        let anchor = hero ?? frontIndex
        let screen = screenPage()
        let layout = StackLayout(width: width, margin: margin, viewport: bounds.width)
        func rest(_ index: Int) -> CGRect {
            let x = layout.left(index, standing: stands, count: items.count, grid: items.last?.shortcuts != nil)
            return CGRect(x: offset + x, y: top, width: width, height: height)
        }
        if let level, items.indices.contains(frontIndex) { stacks?.front[level] = items[frontIndex].id }
        let folded = min(1, max(0, fold))
        stacks?.visibleFold = folded
        var nextVisible = Set<UUID>()
        var origin: CGRect?
        for (depth, group) in context.enumerated() {
            let nearest = depth == context.count - 1
            let amount = nearest ? folded : 0
            let parent = group.parent.children
            let standing = CGFloat(group.index) - group.delta
            let grid = parent.last?.shortcuts != nil
            func left(_ index: Int) -> CGFloat {
                layout.left(index, standing: standing, count: parent.count, grid: grid)
            }
            let rect = CGRect(x: left(group.index), y: top, width: width, height: height)
            origin = rect
            stacks?.frames[parent[group.index].id] = rect

            for (index, item) in group.neighbours {
                let right = index > group.index
                let x = layout.neighbour(at: left(index), right: right, fold: amount,
                                         reduced: Motion.reduced,
                                         peek: abs(index - group.index) == 1 && item.shortcuts == nil)
                guard x < bounds.width + CardView.shadowReach, x + width > -CardView.shadowReach else { continue }
                let card = view(for: item, interactive: false)
                nextVisible.insert(item.id)
                card.spread = 1
                card.displayCover()
                card.bounds.size = CGSize(width: width, height: height + Self.label)
                card.center = CGPoint(x: offset + x + width / 2, y: top + (height - Self.label) / 2)
                // Keep the outside cards in their original order on BOTH
                // sides. In particular the next page always overlaps us.
                let plane = CGFloat(20 - depth * 6)
                card.layer.zPosition = right ? plane + CGFloat(index - group.index) : -plane + CGFloat(index - group.index)
                card.labels = item.shortcuts == nil ? DeckDirector.chrome(progress) * amount : 0
                card.naming = StackLayout.nameOpacity(CGFloat(index) - standing)
                card.titleRoom = index + 1 < parent.count ? left(index + 1) - left(index) - CardView.titleStart - 8 : .greatestFiniteMagnitude
                card.shade = amount
                card.alpha = min(1, max(0, progress)) * (Motion.reduced ? amount : 1)
            }
        }
        let selected = slots.front.flatMap(index(of:)) ?? frontIndex
        let anchorRest = rest(anchor)
        var frames: [Int: CGRect] = [:]
        var onstage = Array(StackLayout.window(count: items.count, standing: stands))
        if let hero, !onstage.contains(hero) { onstage.append(hero) }
        if folded > 0 {
            for id in slots.backs {
                if let index = index(of: id), !onstage.contains(index) { onstage.append(index) }
            }
        }
        for index in onstage {
            let away = CGFloat(index) - stands
            var page = rest(index)
            // The camera follows the page's card; with none to grow, the
            // deck only fades (DeckFade).
            if hero != nil, progress != 1 {
                let steps = CGFloat(abs(index - anchor))
                let lag = min(Self.lagMost, Self.lagStep * steps)
                // The page's own card follows the zoom exactly, a little past
                // its place too; the rest only from their moment to theirs.
                let along = index == anchor ? progress : min(1, max(0, (progress - lag) / (1 - lag)))
                page = Self.camera(page, anchor: anchorRest, screen: screen, along: along)
                if index > anchor {
                    // The newer, which lie over the page's card at rest, kept
                    // clear of the page while it fills the screen, their
                    // shadow too.
                    let start = Self.camera(rest(index), anchor: anchorRest, screen: screen, along: 0)
                    page.origin.x += max(0, screen.maxX + CardView.shadowReach - start.minX) * (1 - along)
                }
            }
            if items[index].isStack {
                stacks?.offsets[items[index].id] = away
                stacks?.frames[items[index].id] = page.offsetBy(dx: -offset, dy: 0)
            }
            if folded > 0, let origin {
                let closed = slots.frame(for: items[index].id, behind: origin).offsetBy(dx: offset, dy: 0)
                page.origin.x += (closed.minX - page.minX) * folded
                page.origin.y += (closed.minY - page.minY) * folded
                page.size.width += (closed.width - page.width) * folded
                page.size.height += (closed.height - page.height) * folded
                // A newer page ends above the selected page. Pass its edge
                // before changing the drawing order, then settle into overlap.
                if index > selected {
                    let open = rest(selected)
                    let frontX = open.minX + (origin.minX + offset - open.minX) * folded
                    page.origin.x = frontX + StackSlots.separation(
                        folded: folded, width: page.width, tucked: closed.minX - offset - origin.minX,
                        spread: rest(index).minX - open.minX)
                }
            }
            frames[index] = CGRect(x: page.minX, y: page.minY - Self.label, width: page.width,
                                   height: page.height + Self.label)
        }
        let labels = DeckDirector.chrome(progress)
        let clockShare = window.map { $0.safeAreaInsets.top / max(1, $0.bounds.height) } ?? 0
        for index in onstage {
            let item = items[index]
            guard let frame = frames[index], cards[item.id]?.leaving != true else { continue }
            let card = view(for: item, interactive: true)
            nextVisible.insert(item.id)
            // A group inside a device is a single page at handoff. Its
            // own neighbours emerge only as the device spreads out.
            if item.isStack { card.spread = origin == nil ? 1 : 1 - folded }
            card.displayCover()
            if card.bounds.size != frame.size { card.bounds.size = frame.size }
            let away = CGFloat(index) - stands
            card.center = CGPoint(x: frame.midX, y: frame.midY)
            let behind = origin != nil && folded > StackSlots.crossing
            let depth = slots.backs.firstIndex(of: item.id).map { $0 + 1 } ?? 0
            card.layer.zPosition = behind ? CGFloat(index == selected ? 3 : depth) : CGFloat(index - frontIndex)
            // Only the card in the middle is named, as in iOS: its name
            // all there within a quarter of a card of the middle, gone by
            // three quarters, whichever way it goes.
            card.naming = StackLayout.nameOpacity(away)
            card.labels = item.shortcuts != nil ? 0 : labels * (origin == nil ? 1 : min(1, max(0, (0.78 - folded) / 0.62)))
            let zooming = index == hero
            let shrunk = min(1, max(0, progress))
            card.corner = zooming ? screenCorner + (CardView.corner - screenCorner) * shrunk : CardView.corner
            card.shade = zooming ? shrunk : 1
            // The colour behind the clock goes into the card with the page,
            // gone a quarter of the way.
            if zooming, let band = zoom.band {
                card.band(band, share: clockShare, shown: max(0, 1 - progress * 4))
            } else {
                card.band(nil, share: 0, shown: 0)
            }
            // Its name stops short of the next card's icon.
            let next = frames[index + 1]
            card.titleRoom = next.map { $0.minX - frame.minX - CardView.titleStart - 8 } ?? .greatestFiniteMagnitude
        }
        for id in visible.subtracting(nextVisible) where cards[id]?.leaving != true {
            cards[id]?.isHidden = true
        }
        if visible != nextVisible || reorder {
            // UIKit hit testing follows subview order, independently of
            // layer depth. A card first seen on a reverse swipe goes behind.
            for index in onstage.sorted() {
                if let card = cards[items[index].id] { scroll.bringSubviewToFront(card) }
            }
            reorder = false
        }
        visible = nextVisible
        lendPicture()
    }

    /// `page`, a card's picture where it rests, seen through the camera that
    /// follows the page's card (`anchor`, where it rests) from the whole
    /// `screen` in: `along` nought, the page's card fills the screen and the
    /// rest sit round it at that size; one, everything where it rests.
    private static func camera(_ page: CGRect, anchor: CGRect, screen: CGRect, along q: CGFloat) -> CGRect {
        guard anchor.width > 1 else { return page }
        let start = screen.width / anchor.width
        let scale = start + (1 - start) * q
        let x = screen.minX + (anchor.minX - screen.minX) * q
        let y = screen.minY + (anchor.minY - screen.minY) * q
        return CGRect(x: x + (page.minX - anchor.minX) * scale, y: y + (page.minY - anchor.minY) * scale,
                      width: page.width * scale, height: page.height * scale)
    }

    /// The whole screen, where the page fills it, in the deck's own space.
    private func screenPage() -> CGRect {
        guard let window else {
            return CGRect(x: scroll.contentOffset.x, y: 0, width: bounds.width, height: bounds.height)
        }
        return scroll.convert(window.bounds, from: window)
    }

    /// The screen's own corners: rounded on an iPhone with no home button.
    private var screenCorner: CGFloat { (window?.safeAreaInsets.bottom ?? 0) > 0 ? Radius.screen : 0 }

    // MARK: the zoom (DeckStage)

    func zoomMoved(_ zoom: DeckZoom) {
        self.zoom = zoom
        lendPicture()
        // Still, and not walked, while the page is on its way: a walk under
        // way ends. Its other touches stay on: a card pulled down is in it,
        // and taking them would end the pull without a word to the card.
        if zoom.resting == scroll.frozen {
            // Frozen first: ending a walk under way may set off a glide,
            // which then finds it frozen.
            scroll.frozen = !zoom.resting
            if !zoom.resting {
                scroll.setContentOffset(scroll.contentOffset, animated: false)
                gliding = false
            } else if step > 0 {
                // Back at rest after a pull that caught it sliding: on a
                // card, not left between two.
                let at = (scroll.contentOffset.x / step).rounded()
                if abs(scroll.contentOffset.x - at * step) > 0.5 {
                    scroll.setContentOffset(CGPoint(x: at * step, y: 0), animated: true)
                }
            }
        }
        place()
    }

    /// The page's card lent the page as it showed, for as long as the zoom
    /// is on its way: once that card is there, as the zoom may come first.
    private func lendPicture() {
        let lend = zoom.picture == nil ? nil : zoom.hero
        guard lend != lentTo else { return }
        if let lentTo { cards[lentTo]?.lend(nil) }
        lentTo = nil
        if let lend, let card = cards[lend] {
            card.lend(zoom.picture)
            lentTo = lend
        }
    }

    func shows(_ tab: Tab.ID) -> Bool {
        guard step > 0, indices[tab] != nil, let card = cards[tab], !card.isHidden, !card.leaving else { return false }
        // On the screen, not only placed: a card a little way off it is
        // placed, and hidden only further on.
        return scroll.convert(card.frame, to: self).intersects(bounds)
    }

    func chose(_ tab: Tab.ID, velocity: CGFloat) -> Bool {
        guard items.contains(where: { $0.id == tab }) else { return false }
        open(tab, velocity)
        return true
    }

    /// A card pulled down: its page grows out of it under the finger, and
    /// let go, comes the rest of the way or goes back into it.
    private func pulled(_ id: Tab.ID, _ pull: CardView.Pull) {
        if let back { back(pull); return }
        guard let director, let item = items.first(where: { $0.id == id }), !item.isStack, item.remote == nil, item.shortcuts == nil else { return }
        switch pull {
        case .began:
            director.grab(id, band: items.first { $0.id == id }?.band)
        case .moved(let down):
            director.follow(DeckDirector.pulled(down))
        case .ended(let speed):
            director.release(velocity: -speed / Metrics.liftTravel)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { place() }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        place()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        dragStart = step > 0 ? scrollView.contentOffset.x / step : 0
        gliding = false
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        gliding = false
    }

    /// Let go: on to wherever the scroll would slow to, settled on a card.
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset target: UnsafeMutablePointer<CGPoint>) {
        let last = CGFloat(max(0, items.count - 1))
        let now = scrollView.contentOffset.x / step
        let moved = now - dragStart
        var card = (target.pointee.x / step).rounded()
        // Which way it is going: the way it was flung, unless that is back
        // against the drag and too slow to mean it (a finger's wobble as it
        // lifts), when the drag's own way.
        var way: CGFloat = abs(velocity.x) > 0.2 ? (velocity.x > 0 ? 1 : -1) : 0
        if abs(moved) >= 0.25, way != 0, way != (moved > 0 ? 1 : -1), abs(velocity.x) < 0.8 { way = moved > 0 ? 1 : -1 }
        // Going one way, it settles on a card that way, never back behind
        // the finger; a drag of a quarter of a card or more goes on at least
        // to the next.
        if way > 0 { card = max(card, now.rounded(.up)) }
        if way < 0 { card = min(card, now.rounded(.down)) }
        if way == 0, abs(moved) >= 0.25 { card = moved > 0 ? max(card, dragStart.rounded() + 1) : min(card, dragStart.rounded() - 1) }
        card = min(last, max(0, card))
        target.pointee.x = card * step
        // Let go standing still, UIKit wouldn't move to it: glide there.
        if velocity.x == 0, abs(scrollView.contentOffset.x - card * step) > 0.5 {
            gliding = true
            // Not if the deck was frozen meanwhile, the page on its way.
            DispatchQueue.main.async { [weak self] in
                guard let self, gliding, !scroll.frozen else { return }
                scrollView.setContentOffset(CGPoint(x: card * step, y: 0), animated: true)
            }
        }
    }
}

/// The deck's scroll: it takes only a sideways drag, leaving up and down to
/// the card under the finger, and none while `frozen`, the page on its way
/// into a card or out of one; one under way then ends.
private final class DeckScroll: UIScrollView {
    var frozen = false {
        didSet { if frozen != oldValue { panGestureRecognizer.isEnabled = !frozen } }
    }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === panGestureRecognizer else { return super.gestureRecognizerShouldBegin(recognizer) }
        guard !frozen else { return false }
        let travel = panGestureRecognizer.translation(in: self), speed = panGestureRecognizer.velocity(in: self)
        let sideways = travel == .zero ? abs(speed.x) >= abs(speed.y) : abs(travel.x) >= abs(travel.y)
        return sideways && super.gestureRecognizerShouldBegin(recognizer)
    }
}

private enum DeckDestination {
    case local(UUID)
    case folder(UUID)
    case device(String)
}

/// A drag carries only a local identity and the actions it can offer.
/// The page itself never goes to the system drag pasteboard.
private struct DeckDrag {
    let id: UUID
    let loose: Bool
    let canFile: Bool
    let canSend: Bool
}

/// One card: its site's icon and name above the page as it last showed. A
/// tap opens it, and so does pulling it down, its page growing out of it
/// under the finger (the deck's zoom); a swipe up throws it, from the speed
/// it is let go at, and one let go too soon settles back.
private final class CardView: UIView, UIGestureRecognizerDelegate, UIContextMenuInteractionDelegate, UIDragInteractionDelegate, UIDropInteractionDelegate {
    var actions: () -> [TabAction] = { [] }
    var accept: (UUID, DeckDestination) -> Void = { _, _ in }
    private var source: DeckDrag?
    private var destination: DeckDestination?
    private var stack = false
    private var synthetic = false
    private var face: UIView?
    private var buttons: UIView?
    private var backs: [CardView] = []
    var spread: CGFloat = 1 {
        didSet { if spread != oldValue { setNeedsLayout() } }
    }
    private var slots = StackSlots([], front: nil)
    private let previewOnly: Bool

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard let source, canTap(), !leaving else { return [] }
        let item = UIDragItem(itemProvider: NSItemProvider())
        item.localObject = source
        return [item]
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool { true }

    private func operation(_ session: UIDropSession) -> UIDropOperation {
        guard !leaving, let source = session.items.first?.localObject as? DeckDrag,
              source.id != id, let destination else { return .cancel }
        switch destination {
        case .local: return source.loose ? .move : .cancel
        case .folder: return source.canFile ? .move : .cancel
        case .device: return source.canSend ? .copy : .cancel
        }
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        operation(session) != .cancel
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: operation(session))
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession) {
        holder.layer.borderColor = UIColor.label.cgColor
        holder.layer.borderWidth = 3
        holder.layer.cornerRadius = corner
        Feel.cross.play()
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) {
        holder.layer.borderWidth = 0
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
        holder.layer.borderWidth = 0
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        guard operation(session) != .cancel, let destination,
              let source = session.items.first?.localObject as? DeckDrag else { return }
        accept(source.id, destination)
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard canTap(), !leaving, holder.bounds.contains(location) else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: self?.actions().map(\.element) ?? [])
        }
    }

    /// A finger pulling the card down: how far down it has come, in points,
    /// and the speed it lets go at, in points a second, down.
    enum Pull {
        case began
        case moved(CGFloat)
        case ended(CGFloat)
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configuration: UIContextMenuConfiguration,
                                highlightPreviewForItemWithIdentifier identifier: NSCopying) -> UITargetedPreview? {
        let parameters = UIPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: picture.bounds, cornerRadius: corner)
        return UITargetedPreview(view: picture, parameters: parameters)
    }

    var id: Tab.ID
    var open: () -> Void = {}
    /// Thrown: the deck closes its tab and closes up, as it flies.
    var thrown: () -> Bool = { false }
    /// Out of sight: the deck lets it go.
    var gone: () -> Void = {}
    /// Pulled down: the deck's zoom follows the finger back to the page.
    var pull: (Pull) -> Void = { _ in }
    /// Whether it may be tapped now: the deck at rest and still. A touch
    /// that stops the deck sliding is only that, as in iOS.
    var canTap: () -> Bool = { true }
    /// Whether it may be pulled or thrown now: the deck at rest, not the
    /// page on its way into a card or out of one.
    var canMove: () -> Bool = { true }
    var catchingFold: () -> Bool = { false }
    /// On its way out: kept until it is out of sight, placed no more.
    private(set) var leaving = false
    /// How much of its name shows, by how near the middle it is.
    var naming: CGFloat = 1 {
        didSet { if naming != oldValue { label() } }
    }
    /// How much of its icon and name show, as the zoom brings them in.
    var labels: CGFloat = 1 {
        didSet { if labels != oldValue { label() } }
    }
    /// Its page's corners: the screen's as it zooms, a card's at rest.
    var corner: CGFloat = CardView.corner {
        didSet {
            guard corner != oldValue else { return }
            picture.layer.cornerRadius = corner
            setNeedsLayout()
        }
    }
    /// How much of its shadow and edge show: none on the whole screen.
    var shade: CGFloat = 1 {
        didSet { if shade != oldValue { restyle() } }
    }
    /// How far its name may run before the next card's icon.
    var titleRoom: CGFloat = .greatestFiniteMagnitude {
        didSet { if titleRoom != oldValue { setNeedsLayout() } }
    }
    /// Its own picture, and one lent it for the zoom: the page as drawn,
    /// sharp on the whole screen.
    private var own: UIImage?
    private var lent: UIImage?
    private let fade = CAGradientLayer()
    /// The colour behind the clock, over the top of the page as it grows out
    /// of the card or goes into it.
    private let band = UIView()
    private var bandShare: CGFloat = 0
    /// What the finger on it is doing: throwing it up, pulling it down, or
    /// nothing (a pull the deck wasn't ready for); and where a pull set off.
    private enum Way {
        case throwing, pulling, ignored
    }
    private var way = Way.ignored
    private var pullFrom: CGFloat = 0
    /// Where a pull last moved, and when: a finger that has stopped before
    /// it lifts has no speed, whatever the last moves said.
    private var pulledTo: CGFloat = 0
    private var pulledAt: CFTimeInterval = 0

    private let icon = UIImageView()
    private let ring = LoadingRing.RingView()
    private let title = UILabel()
    private let count = UILabel()
    private let holder = UIView()
    private let picture = UIImageView()
    /// What stands in for a page not yet photographed: its icon's colour,
    /// washed down the card, and the icon large, or the site's letter.
    private let standIn = UIView()
    private let wash = CAGradientLayer()
    private let bigIcon = UIImageView()
    private let letter = UILabel()
    private var settling: UIViewPropertyAnimator?
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))

    static let corner = Radius.card
    /// The site's icon, and where its name starts after it.
    static let iconSize: CGFloat = 18
    static let titleStart: CGFloat = iconSize + 6
    /// Its shadow: light on the light ground, where a heavy one reads as
    /// dirt, and stronger on the dark, where a light one wouldn't show.
    private static let shadowLight: CGFloat = 0.16
    private static let shadowDark: CGFloat = 0.40
    private static let shadowRadius: CGFloat = 16
    private static let shadowDrop: CGFloat = 6
    /// How far past its edge its shadow shows.
    static let shadowReach: CGFloat = shadowRadius + shadowDrop
    /// How much of the faint grey its edge is drawn in.
    private static let edge: CGFloat = 0.35
    /// Thrown up past this much of its height, it goes when let go.
    private static let throwLine: CGFloat = 0.2
    private var shadowFor: CGRect = .zero

    /// The page's place within the card: from the card's own size, so it is
    /// right as soon as the deck has sized it, before its parts are laid out.
    var page: CGRect {
        CGRect(x: 0, y: CardDeck.label, width: bounds.width, height: max(0, bounds.height - CardDeck.label))
    }

    init(id: Tab.ID, previewOnly: Bool = false) {
        self.id = id
        self.previewOnly = previewOnly
        super.init(frame: .zero)
        if !previewOnly {
            let drag = UIDragInteraction(delegate: self)
            drag.isEnabled = true
            holder.addInteraction(drag)
            holder.addInteraction(UIDropInteraction(delegate: self))
            holder.addInteraction(UIContextMenuInteraction(delegate: self))
        }
        icon.contentMode = .scaleAspectFit
        icon.layer.cornerRadius = Radius.smallIcon
        icon.layer.cornerCurve = .continuous
        icon.clipsToBounds = true
        icon.tintColor = UIColor(Tokens.Palette.muted)
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        ring.isHidden = true
        title.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 13, weight: .semibold))
        // Following Dynamic Type as far as the deck's cap (DeckView).
        title.adjustsFontForContentSizeCategory = true
        title.textColor = UIColor(Tokens.Palette.ink)
        // Its end fades rather than stopping hard, where room runs out.
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        // A shadow drawn from its outline, once, not blurred every frame.
        holder.layer.shadowColor = UIColor.black.cgColor
        holder.layer.shadowRadius = Self.shadowRadius
        holder.layer.shadowOffset = CGSize(width: 0, height: Self.shadowDrop)
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = Self.corner
        picture.layer.cornerCurve = .continuous
        // A faint edge, so a white page holds its shape on a light ground
        // and a dark one on the dark.
        picture.layer.borderWidth = 0.5
        restyle()
        registerForTraitChanges(UITraitCollection.systemTraitsAffectingColorAppearance) { (card: CardView, _) in
            card.restyle()
        }
        standIn.backgroundColor = .systemBackground
        standIn.layer.addSublayer(wash)
        bigIcon.contentMode = .scaleAspectFit
        bigIcon.layer.cornerRadius = 15
        bigIcon.layer.cornerCurve = .continuous
        bigIcon.clipsToBounds = true
        let bold = UIFont.systemFont(ofSize: 48, weight: .bold)
        letter.font = bold.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 48) } ?? bold
        letter.textColor = UIColor.white.withAlphaComponent(0.9)
        letter.textAlignment = .center
        standIn.addSubview(bigIcon)
        standIn.addSubview(letter)
        picture.addSubview(standIn)
        band.isHidden = true
        band.isUserInteractionEnabled = false
        picture.addSubview(band)
        addSubview(icon)
        addSubview(ring)
        addSubview(title)
        count.font = title.font
        count.adjustsFontForContentSizeCategory = true
        count.textColor = .secondaryLabel
        addSubview(count)
        addSubview(holder)
        holder.addSubview(picture)
        tap.delegate = self
        pan.delegate = self
        addGestureRecognizer(tap)
        addGestureRecognizer(pan)
        isUserInteractionEnabled = !previewOnly
        accessibilityElementsHidden = previewOnly
        isAccessibilityElement = !previewOnly
        accessibilityTraits = .button
    }

    /// The card is the accessibility element. Read the current actions
    /// when asked, including devices and spaces added since it was drawn.
    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            actions().flatMap { item in
                let choices = item.choices.isEmpty ? [item] : item.choices
                return choices.map { choice in
                    let name = item.choices.isEmpty ? item.title : "\(item.title) \(choice.title)"
                    return UIAccessibilityCustomAction(name: name) { [weak self] _ in
                        guard let self, canMove(), !leaving else { return false }
                        choice.perform()
                        return true
                    }
                }
            }
        }
        set { super.accessibilityCustomActions = newValue }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let mark = CGRect(x: 0, y: (CardDeck.label - Self.iconSize) / 2, width: Self.iconSize, height: Self.iconSize)
        icon.frame = mark
        ring.frame = CGRect(x: mark.midX - Metrics.ring / 2, y: mark.midY - Metrics.ring / 2,
                            width: Metrics.ring, height: Metrics.ring)
        let available = max(0, min(bounds.width - Self.titleStart, titleRoom))
        let countWidth = count.text == nil ? 0 : ceil(count.intrinsicContentSize.width)
        let room = max(0, available - countWidth)
        count.isHidden = countWidth == 0 || room < 30
        count.frame = CGRect(x: Self.titleStart + min(room, ceil(title.intrinsicContentSize.width)),
                             y: 0, width: countWidth, height: CardDeck.label)
        title.frame = CGRect(x: Self.titleStart, y: 0, width: room, height: CardDeck.label)
        let long = title.intrinsicContentSize.width > room + 0.5
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if long, room > 30 {
            title.lineBreakMode = .byClipping
            fade.frame = title.bounds
            fade.locations = [0, NSNumber(value: Double((room - 28) / room)), 1]
            if title.layer.mask !== fade { title.layer.mask = fade }
        } else {
            title.lineBreakMode = .byTruncatingTail
            if title.layer.mask != nil { title.layer.mask = nil }
        }
        let page = CGRect(x: 0, y: CardDeck.label, width: bounds.width, height: max(0, bounds.height - CardDeck.label))
        if holder.frame != page {
            holder.frame = page
            picture.frame = holder.bounds
            standIn.frame = picture.bounds
            wash.frame = standIn.bounds
            bigIcon.frame = CGRect(x: (page.width - 64) / 2, y: (page.height - 64) / 2, width: 64, height: 64)
            letter.frame = standIn.bounds
        }
        for back in backs {
            let target = slots.frame(for: back.id, behind: page, spread: spread)
            back.shade = 0.4 * spread
            back.frame = CGRect(x: target.minX, y: target.minY - CardDeck.label,
                                width: target.width, height: target.height + CardDeck.label)
        }
        face?.frame = picture.bounds
        buttons?.frame = page
        let bandFrame = CGRect(x: 0, y: 0, width: picture.bounds.width, height: picture.bounds.height * bandShare)
        if band.frame != bandFrame { band.frame = bandFrame }
        let shadow = CGRect(origin: CGPoint(x: corner, y: 0), size: page.size)
        if shadow != shadowFor {
            shadowFor = shadow
            holder.layer.shadowPath = UIBezierPath(roundedRect: holder.bounds, cornerRadius: corner).cgPath
        }
        CATransaction.commit()
    }

    /// The colour behind the clock over the top `share` of its page, as much
    /// as `shown` of it; nil for none.
    func band(_ colour: UIColor?, share: CGFloat, shown: CGFloat) {
        let hidden = colour == nil || shown <= 0
        if band.isHidden != hidden { band.isHidden = hidden }
        guard !hidden else { return }
        if band.backgroundColor != colour { band.backgroundColor = colour }
        if band.alpha != shown { band.alpha = shown }
        if bandShare != share {
            bandShare = share
            setNeedsLayout()
        }
    }

    /// A picture lent for the zoom, in place of its own, or nil for its own.
    func lend(_ shown: UIImage?) {
        lent = shown
        let image = lent ?? own
        if picture.image !== image { picture.image = image }
        standIn.isHidden = image != nil
    }

    /// Its edge and shadow for the look it is drawn in, as much as `shade`
    /// says: a shadow that shows on the dark ground is a heavy one on the
    /// light.
    private func restyle() {
        let edge = UIColor(Tokens.Palette.faint).withAlphaComponent(Self.edge * shade)
        picture.layer.borderColor = edge.resolvedColor(with: traitCollection).cgColor
        let strength = traitCollection.userInterfaceStyle == .dark ? Self.shadowDark : Self.shadowLight
        holder.layer.shadowOpacity = Float(strength * shade)
    }

    private func label() {
        let icons = labels
        if icon.alpha != icons { icon.alpha = icons }
        if ring.alpha != icons { ring.alpha = icons }
        let named = naming * labels
        if title.alpha != named { title.alpha = named; count.alpha = named }
    }

    func show(_ item: DeckItem) {
        if let shortcuts = item.shortcuts {
            isAccessibilityElement = false
            holder.isHidden = true
            tap.isEnabled = false
            pan.isEnabled = false
            labels = 0
            let config = UIHostingConfiguration { shortcuts }.margins(.all, 0)
            if let view = buttons as? UIContentView {
                view.configuration = config
            } else {
                let view = config.makeContentView()
                addSubview(view)
                buttons = view
                setNeedsLayout()
            }
            return
        }
        destination = item.destination
        if !item.isPrivate, !item.isStack, item.isOrdinary || item.pin != nil {
            let page = Continuity.page(item.address) != nil
            source = DeckDrag(id: item.id, loose: item.pin == nil,
                              canFile: item.pin.map { !$0.shared && $0.def.listed == true } ?? page,
                              canSend: page)
        } else {
            source = nil
        }
        stack = item.isStack
        synthetic = stack || item.remote != nil || item.pin != nil
        let page = item.frontPage
        if stack && !previewOnly {
            slots = item.slots
            pendingBacks = item.backPages
        } else if !backs.isEmpty {
            pendingBacks = []
        }
        own = page.picture
        cover = page.remote != nil && own == nil ? page : nil
        if cover == nil { face?.removeFromSuperview(); face = nil }

        let image = lent ?? own
        if picture.image !== image { picture.image = image }
        standIn.isHidden = image != nil
        if page.picture == nil {
            let colour = page.accent ?? .systemGray
            wash.colors = [colour.withAlphaComponent(0.5).cgColor, colour.withAlphaComponent(0.12).cgColor]
            bigIcon.image = page.icon
            bigIcon.isHidden = page.icon == nil
            letter.text = page.icon == nil ? (page.letter ?? "") : nil
        }
        let mark = item.icon ?? UIImage(systemName: item.isPrivate ? "eye.slash" : "globe")
        let tint = StackTint(rawValue: item.folder?.colour ?? item.group?.colour ?? "") ?? .stone
        icon.tintColor = stack ? UIColor(tint.color) : UIColor(Tokens.Palette.muted)
        if icon.image !== mark {
            icon.image = mark
            icon.contentMode = item.icon == nil ? .center : .scaleAspectFit
        }
        // Loading, the ring turns where its icon was.
        icon.isHidden = item.isLoading
        ring.isHidden = !item.isLoading
        let closed = item.putAway || item.pin?.tab.restsAtHome == true
        let suffix = stack ? " · \(item.pageCount)" : closed ? " · Closed" : nil
        if title.text != item.title || count.text != suffix {
            title.text = item.title
            count.text = suffix
            setNeedsLayout()
        }
        guard !previewOnly else { return }
        accessibilityIdentifier = stack ? "deck-stack" : "tab-card"
        if item.remote != nil { accessibilityIdentifier = own == nil ? "remote-card" : "remote-preview" }
        if let pin = item.pin { accessibilityIdentifier = "tabs-pin-\(pin.id.uuidString)" }
        if let folder = item.folder { accessibilityIdentifier = "tabs-folder-\(folder.id.uuidString)" }
        accessibilityLabel = item.title
        if let pin = item.pin {
            let scope = pin.shared ? "Pinned in every space" : "Pinned"
            accessibilityValue = closed ? "\(scope), closed" : scope
        } else if let remote = item.remote {
            let progress = remote.page.scroll.map { "\(Int(min(1, max(0, $0)) * 100)) percent read" }
            accessibilityValue = [remote.deviceName, item.space, remote.page.address?.host(), progress]
                .compactMap { $0 }.joined(separator: ", ")
        } else {
            accessibilityValue = item.putAway ? "Closed" : stack ? "\(item.pageCount) tabs" : item.isLoading ? "Loading" : nil
        }
    }

    // Offscreen device pages may number in the hundreds. Build their
    // SwiftUI faces only when they enter the visible part of the deck.
    private var cover: DeckItem?
    private var pendingBacks: [DeckItem]?

    /// Reuse the card renderer, including its actual page snapshot or its
    /// loading cover. A preview never makes another stack of views.
    private func showBacks(_ pages: [DeckItem]) {
        let old = backs
        backs = pages.map { page in
            let back = old.first { $0.id == page.id } ?? CardView(id: page.id, previewOnly: true)
            back.show(page)
            back.displayCover()
            back.labels = 0
            insertSubview(back, belowSubview: holder)
            return back
        }
        for back in old where !backs.contains(back) { back.removeFromSuperview() }
        setNeedsLayout()
    }

    func displayCover() {
        if let pendingBacks {
            self.pendingBacks = nil
            showBacks(pendingBacks)
        }
        if let item = cover, let remote = item.remote {
            cover = nil
            let config = UIHostingConfiguration {
                RemoteCover(offer: remote, space: item.space, tint: item.accent)
            }.margins(.all, 0)
            if let view = face as? UIContentView {
                view.configuration = config
            } else {
                let view = config.makeContentView()
                view.isUserInteractionEnabled = false
                standIn.addSubview(view)
                face = view
            }
            setNeedsLayout()
        } else if own != nil || !synthetic {
            face?.removeFromSuperview()
            face = nil
        }
    }

    @objc private func tapped() {
        guard !leaving else { return }
        open()
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // A touch that stops the deck sliding is only that, as in iOS.
        recognizer === tap ? canTap() : true
    }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === pan else { return super.gestureRecognizerShouldBegin(recognizer) }
        let travel = pan.translation(in: self), speed = pan.velocity(in: self)
        return travel == .zero ? abs(speed.y) > abs(speed.x) : abs(travel.y) > abs(travel.x)
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        let travel = pan.translation(in: superview).y, speed = pan.velocity(in: superview).y
        if pan.state == .began {
            // Down opens it, up throws it: whichever way the finger set off.
            let down = catchingFold() || (travel == 0 ? speed > 0 : travel > 0)
            way = !canMove() || leaving ? .ignored : down ? .pulling : stack ? .ignored : .throwing
            pullFrom = travel
        }
        switch way {
        case .pulling: pulling(pan.state, down: travel - pullFrom, speed: speed)
        case .throwing: throwing(pan.state, travel: travel, speed: speed)
        case .ignored: break
        }
    }

    private func pulling(_ state: UIGestureRecognizer.State, down: CGFloat, speed: CGFloat) {
        if down != pulledTo || state == .began {
            pulledTo = down
            pulledAt = CACurrentMediaTime()
        }
        switch state {
        case .began:
            pull(.began)
            pull(.moved(down))
        case .changed:
            pull(.moved(down))
        case .ended:
            pull(.ended(CACurrentMediaTime() - pulledAt > Tokens.Motion.still ? 0 : speed))
        case .cancelled, .failed:
            pull(.ended(0))
        default:
            break
        }
    }

    private func throwing(_ state: UIGestureRecognizer.State, travel: CGFloat, speed: CGFloat) {
        switch state {
        case .began, .changed:
            if state == .began {
                Feel.tick.prepare()
                Feel.cross.prepare()
            }
            settling?.stopAnimation(true)
            settling = nil
            let was = transform.ty
            // Up follows the finger; down gives only a little.
            let lift = travel < 0 ? travel : 60 * (1 - 1 / (travel / 120 + 1))
            transform = CGAffineTransform(translationX: 0, y: lift)
            alpha = fading(lift)
            // Felt where letting go would throw it, and where it wouldn't.
            if state == .changed, past(was) != past(lift) { Feel.cross.play() }
        case .ended, .cancelled:
            let lift = transform.ty
            // Not once the page is on its way, a second finger having set it
            // off: the card settles back instead.
            if state == .ended, canMove(), past(lift) || (speed < -700 && lift < 0), thrown() {
                leaving = true
                let away = -(window?.bounds.height ?? 900) - bounds.height
                let flight = UIViewPropertyAnimator(duration: 0.42, timingParameters: UISpringTimingParameters(
                    dampingRatio: 1, initialVelocity: CGVector(dx: 0, dy: away != lift ? speed / (away - lift) : 0)))
                flight.addAnimations { self.transform = CGAffineTransform(translationX: 0, y: away) }
                // Gone about as far up as the fade says, not drawn out over
                // the whole flight off the screen.
                UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                    self.alpha = 0
                }
                flight.addCompletion { _ in
                    self.removeFromSuperview()
                    self.gone()
                }
                flight.startAnimation()
            } else {
                let back = UIViewPropertyAnimator(duration: 0.45, timingParameters: UISpringTimingParameters(
                    dampingRatio: 1, initialVelocity: CGVector(dx: 0, dy: lift != 0 ? speed / -lift : 0)))
                back.addAnimations {
                    self.transform = .identity
                    self.alpha = 1
                }
                back.startAnimation()
                settling = back
            }
        default:
            break
        }
    }

    /// Lifted this far, whether letting go throws it.
    private func past(_ lift: CGFloat) -> Bool { lift < -bounds.height * Self.throwLine }

    /// How much of it shows lifted this far: fading as it rises, gone a
    /// little beyond its own height.
    private func fading(_ lift: CGFloat) -> CGFloat {
        max(0, 1 + min(0, lift) / (max(1, page.height) * 1.4))
    }
}
