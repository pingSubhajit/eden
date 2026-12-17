import EdenCore
import SwiftUI

// Your other devices' open tabs, as sync last heard of them (Syncing): on
// the iPad, sections at the foot of the sidebar; on the iPhone, as stacks
// in the deck. A tap opens the page in a new tab here.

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

/// A device's pages, under the spaces they are open in while spaces are on.
func grouped(_ device: DeviceTabs, in browser: Browser) -> [(title: String?, pages: [DeviceTabs.Page])] {
    guard browser.settings.usesSpaces else { return [(nil, device.tabs)] }
    return Elsewhere.bySpace(device.tabs, order: browser.spaces.map(\.id)).map { group in
        (group.space.flatMap { browser.library.space($0)?.name }, group.pages)
    }
}

/// One of another device's pages: a tap brings it here, to its tab if it is
/// open here already.
private struct ElsewhereRow: View {
    let browser: Browser
    let device: DeviceTabs
    let page: DeviceTabs.Page
    var opened: () -> Void = {}

    var body: some View {
        Button {
            browser.open(Elsewhere.Offer(device: device, page: page))
            opened()
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(page.shownTitle).lineLimit(1)
                    Text(page.address.map(Address.pretty) ?? page.url)
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if browser.isOpenHere(page) {
                    Text("Open Here").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(browser.isOpenHere(page) ? "Switches to it here" : "Opens it here")
        .swipeActions { CloseElsewhere(browser: browser, device: device, page: page) }
        .contextMenu {
            Button("Open in New Tab", systemImage: "plus.square.on.square") { browser.openCopy(page, from: device.name) }
            CloseElsewhere(browser: browser, device: device, page: page)
        }
        .accessibilityIdentifier("other-tab")
    }
}

/// The iPad's sidebar: a section for each device, its pages under their
/// spaces.
struct OtherDeviceSections: View {
    let browser: Browser

    var body: some View {
        ForEach(browser.elsewhere.filter(\.hasTabs), id: \.device) { device in
            Section {
                ForEach(Array(grouped(device, in: browser).enumerated()), id: \.offset) { _, group in
                    if let title = group.title {
                        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    ForEach(Array(group.pages.enumerated()), id: \.offset) { _, page in
                        ElsewhereRow(browser: browser, device: device, page: page)
                    }
                }
            } header: {
                Menu {
                    Button("Open All Here", systemImage: "square.stack") { browser.openAllHere(device) }
                    ForEach(Array(Elsewhere.byGroup(device.tabs, groups: device.groups).enumerated()), id: \.offset) { _, section in
                        if let group = section.group {
                            Button("Open “\(group.name)” in Tab Group", systemImage: "rectangle.stack.badge.plus") {
                                browser.importGroup(group, from: device)
                            }
                        }
                    }
                } label: {
                    Label(device.name, systemImage: device.kind.symbol)
                    Image(systemName: "chevron.down")
                }
            }
        }
    }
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
        let space = space(of: offer.page)
        let identity = History.identity(for: url)
        let arrival = Tab.Arrival(page: url, scroll: offer.page.scroll, reading: offer.page.reading == true,
                                  from: offer.deviceName)
        let open = ordinaryTabs.filter { $0.url.map(History.identity(for:)) == identity }
        if let here = open.first(where: { $0.owner == .space(space) }) ?? open.first {
            select(here)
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
