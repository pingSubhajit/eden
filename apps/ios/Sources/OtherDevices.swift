import EdenCore
import SwiftUI

// Your other devices' open tabs, as sync last heard of them (Syncing): on
// the iPad, folded into its column (PadRows.swift); on the iPhone, stacks in
// the deck. A tap opens the page in a new tab here.

extension DeviceTabs.Kind {
    var symbol: String {
        switch self {
        case .mac: return "laptopcomputer"
        case .iphone: return "iphone"
        case .ipad: return "ipad"
        }
    }
}

extension DeviceTabs.Page {
    var address: URL? { URL(string: url) }
    var shownTitle: String { title.isEmpty ? (address.map(Address.pretty) ?? url) : title }
}

// MARK: - opening them here

extension Browser {
    /// Your other devices' open tabs, freshest first: none while sync is off.
    var elsewhere: [DeviceTabs] { sync?.otherTabs ?? [] }

    /// Every page open here, by History.identity.
    var openHere: Set<String> { Set(ordinaryTabs.compactMap { $0.putAway ? nil : $0.url.map(History.identity(for:)) }) }

    /// Whether a page from another device is open here already.
    func isOpenHere(_ page: DeviceTabs.Page) -> Bool {
        guard let url = page.address else { return false }
        return openHere.contains(History.identity(for: url))
    }

    /// A page from another device, here: its tab if it is open here already
    /// — the one in its own space first — never a second; otherwise opened
    /// in the space it was open in, when this device has it, read as far
    /// down and as an article if it was. `empty`: a tab with nowhere to be
    /// yet, to open it in rather than beside.
    func open(_ offer: Elsewhere.Offer, in empty: Tab? = nil) {
        guard let url = offer.page.address else { return }
        // A handoff can arrive while another profile is in front. Route it
        // before looking up an existing tab, even if both have this URL.
        if let id = offer.page.space, let owner = siblings.first(where: { $0.library.space(id) != nil }),
           owner !== self {
            profiles?.open(owner.profile.id)
            owner.open(offer, in: owner.active.flatMap { $0.url == nil && !$0.isPrivate ? $0 : nil })
            return
        }
        let space = space(of: offer.page)
        let identity = History.identity(for: url)
        let arrival = Tab.Arrival(page: url, scroll: offer.page.scroll, reading: offer.page.reading == true,
                                  from: offer.deviceName)
        let open = ordinaryTabs.filter { $0.url.map(History.identity(for:)) == identity }
        if let here = open.first(where: { $0.owner == .space(space) }) ?? open.first {
            // Asked for beside a page, it goes there.
            if !fill(draftPlace, with: here) { pick(here) }
            // Shown as it was left there, when there was anything to carry.
            if arrival.scroll != nil || arrival.reading { here.carry(on: arrival) }
            return
        }
        if let empty, empty.url == nil, empty.owner == .space(space) {
            empty.arrival = arrival
            empty.load(url)
            select(empty)
            return
        }
        if space != spaceID { enter(space) }
        newTab(url: url).arrival = arrival
    }

    func openCopy(_ page: DeviceTabs.Page, from device: String) {
        addRemotePages([page], from: device, group: nil, selectFirst: true)
    }

    func openAllHere(_ device: DeviceTabs) {
        var existing = openHere
        let missing = device.tabs.filter { page in
            guard let url = Continuity.page(page.address) else { return false }
            return existing.insert(History.identity(for: url)).inserted
        }
        addRemotePages(missing, from: device.name, group: nil, selectFirst: false)
    }

    func importGroup(_ group: DeviceTabs.Group, from device: DeviceTabs) {
        let name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let local = DeviceTabs.Group(id: UUID(), name: name.isEmpty ? "Group" : String(name.prefix(200)), colour: group.colour)
        addRemotePages(device.tabs.filter { $0.group == group.id }, from: device.name, group: local, selectFirst: true)
    }

    /// The space a page from another device goes in here: the one it was
    /// in there, when this device has it, else the one in front.
    private func space(of page: DeviceTabs.Page) -> UUID {
        page.space.flatMap { settings.usesSpaces && library.space($0) != nil ? $0 : nil } ?? spaceID
    }

    /// A page another device sent here (the Mac's Sync.askToOpen), opened
    /// behind the page in front: in its space, after that space's last tab
    /// (Browser.backgroundTab). Nothing when it is open here already.
    func openSent(_ page: DeviceTabs.Page) {
        guard let url = page.address else { return }
        let identity = History.identity(for: url)
        guard !ordinaryTabs.contains(where: { $0.url.map(History.identity(for:)) == identity }) else { return }
        backgroundTab(url: url, title: page.title, in: space(of: page))
    }
}

extension Array where Element == DeviceTabs.Page {
    var copyLinks: TabAction {
        .copyLinks(compactMap { Continuity.page($0.address) })
    }
}

struct CloseElsewhere: View {
    let browser: Browser
    let device: DeviceTabs
    let page: DeviceTabs.Page

    var body: some View {
        Button("Close Tab on \(device.name)", systemImage: "xmark", role: .destructive) {
            browser.sync?.close(page, on: device)
        }
    }
}
