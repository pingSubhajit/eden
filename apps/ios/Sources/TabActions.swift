import EdenCore
import SwiftUI
import UIKit
import WebKit

/// The deck draws its menu with UIKit, the sidebar with SwiftUI. Both act
/// on the tab that was held, even if another one is in front.
struct TabAction: Identifiable {
    let title: String
    let symbol: String
    var destructive = false
    var choices: [TabAction] = []
    /// For one choice among several, whether it is the one now.
    var isOn: Bool?
    /// Shown as a dot of this colour, in the symbol's place.
    var swatch: GroupColour?
    var perform: () -> Void = {}
    var id: String { title }

    init(_ title: String, _ symbol: String, destructive: Bool = false,
         choices: [TabAction] = [], perform: @escaping () -> Void = {}) {
        self.title = title
        self.symbol = symbol
        self.destructive = destructive
        self.choices = choices
        self.perform = perform
    }

    static func copyLinks(_ links: [URL]) -> TabAction {
        TabAction("Copy All Links", "doc.on.doc") { Browser.copyLinks(links) }
    }

    var element: UIMenuElement {
        if !choices.isEmpty { return UIMenu(title: title, image: image, children: choices.map(\.element)) }
        return UIAction(title: title, image: image, attributes: destructive ? .destructive : [],
                        state: isOn == true ? .on : .off) { _ in perform() }
    }

    @ViewBuilder var button: some View {
        if let isOn {
            // What a menu draws with a tick beside it.
            Toggle(isOn: Binding(get: { isOn }, set: { _ in perform() })) { label }
        } else {
            Button(role: destructive ? .destructive : nil, action: perform) { label }
        }
    }

    private var label: some View {
        Label { Text(title) } icon: { if let image { Image(uiImage: image) } }
    }

    private var image: UIImage? {
        // A menu draws every symbol in its own ink unless told otherwise.
        swatch.map { UIImage(systemName: "circle.fill")?.withTintColor($0.dot, renderingMode: .alwaysOriginal) } ?? UIImage(systemName: symbol)
    }

    /// The colours a group or a folder can wear, the one it wears ticked.
    static func colours(of worn: String?, pick: @escaping (GroupColour) -> Void) -> TabAction {
        TabAction("Colour", "paintpalette", choices: GroupColour.allCases.map { colour in
            var choice = TabAction(colour.name, "circle") { pick(colour) }
            choice.isOn = GroupColour(synced: worn) == colour
            choice.swatch = colour
            return choice
        })
    }
}

extension Tab {
    /// Quietens the page playing here, or lets it be heard again.
    func toggleMuted() {
        guard let muted = mediaMuted else { return }
        run("globalThis.edenMute?.(\(!muted))")
    }
}

extension Browser {
    func copyFolderLinks(_ folder: PinFolder) -> TabAction? {
        guard let pins = pinFolder(folder.id)?.rows else { return nil }
        let links = pins.compactMap { Continuity.page($0.def.homeURL) }
        return links.isEmpty ? nil : .copyLinks(links)
    }

    static func copyLinks(_ links: [URL]) {
        guard !links.isEmpty else { return }
        UIPasteboard.general.string = links.map(\.absoluteString).joined(separator: "\n")
    }

    func matchingTabs(_ query: String, private isPrivate: Bool) -> [Tab] {
        let tabs = isPrivate ? privateTabs : looseTabs
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return tabs }
        return tabs.filter {
            $0.group?.name.localizedCaseInsensitiveContains(words) == true ||
                $0.displayTitle.localizedCaseInsensitiveContains(words) ||
                $0.url?.absoluteString.localizedCaseInsensitiveContains(words) == true
        }
    }

    /// Moving across sign-ins needs a fresh web view in the destination.
    /// Don't copy cookies or the old page's image into the other space.
    func moveTab(_ tab: Tab, to space: UUID) {
        guard tab.browser === self, !tab.isPrivate, tab.pin == nil, settings.usesSpaces,
              tab.owner != .space(space), library.space(space) != nil,
              let url = Continuity.page(tab.url) else { return }
        let moved = backgroundTab(url: url, title: tab.title, in: space)
        moved.nickname = tab.nickname
        close(tab, remembered: false)
    }

    func tabActions(_ tab: Tab, rename: @escaping () -> Void, closeTab: @escaping () -> Void) -> [TabAction] {
        guard tab.browser === self else { return [] }
        var list: [TabAction] = []
        if let url = Continuity.page(tab.url) {
            list.append(TabAction("Duplicate", "plus.square.on.square") {
                guard tab.browser === self else { return }
                self.newTab(url: url, private: tab.isPrivate, select: false, after: tab)
            })
            list.append(TabAction("Copy Link", "doc.on.doc") { UIPasteboard.general.url = url })
            list.append(TabAction("Share", "square.and.arrow.up") { ShareSheet.present(url) })
            if canPin(tab) {
                list.append(TabAction("Pin \(pinKind(tab))", "pin") { if tab.browser === self { self.pin(tab) } })
            }
            if let muted = tab.mediaMuted {
                list.append(TabAction(muted ? "Unmute" : "Mute", muted ? "speaker.wave.2" : "speaker.slash") { tab.toggleMuted() })
            }
            list.append(TabAction("Rename…", "pencil", perform: rename))
            list += destinations(for: tab)
        }
        if let split = splitAction(for: tab) { list.append(split) }
        list += neighbourActions(for: tab)
        list.append(TabAction("Close Tab", "xmark", destructive: true, perform: closeTab))
        return list
    }

    func destinations(for tab: Tab) -> [TabAction] {
        guard !tab.isPrivate else { return [] }
        var list: [TabAction] = []
        let destinations = spaces.filter { tab.owner != .space($0.id) }
        if settings.usesSpaces, !destinations.isEmpty {
            list.append(TabAction("Move to Space", "folder", choices: destinations.map { space in
                TabAction(space.name, space.symbol) { self.moveTab(tab, to: space.id) }
            }))
        }
        if !elsewhere.isEmpty {
            list.append(TabAction("Send to", "paperplane", choices: elsewhere.map { device in
                TabAction(device.name, device.kind.symbol) { self.sync?.send(tab, to: device) }
            }))
        }
        return list
    }

    /// The same neighbours as Close Other Tabs. A folded group, a pin
    /// or a tab in another Space is never swept up with the loose tabs.
    func neighbourActions(for tab: Tab) -> [TabAction] {
        guard let others = closeOthersAction(for: tab) else { return [] }
        var actions = [others]
        let group = tab.group?.id
        // Those it is shown with are neither above it nor below.
        let shown = Set(pages(with: tab).map(\.id))
        let peers = (tab.isPrivate ? privateTabs : looseTabs).filter {
            !$0.putAway && $0.group?.id == group && ($0 === tab || !shown.contains($0.id))
        }
        guard let index = peers.firstIndex(where: { $0 === tab }) else { return actions }
        for above in [true, false] {
            let targets = above ? peers[..<index] : peers[(index + 1)...]
            guard !targets.isEmpty else { continue }
            let ids = Set(targets.map(\.id))
            actions.append(TabAction(above ? "Close Tabs Above" : "Close Tabs Below",
                                     above ? "arrow.up.to.line" : "arrow.down.to.line", destructive: true) {
                // A menu may outlast a sync, a reorder or a change of Space.
                guard tab.group?.id == group else { return }
                let current = (tab.isPrivate ? self.privateTabs : self.looseTabs)
                    .filter { !$0.putAway && $0.group?.id == group }
                guard let pivot = current.firstIndex(where: { $0 === tab }) else { return }
                let side = above ? current[..<pivot] : current[(pivot + 1)...]
                self.closeWithUndo(side.filter { ids.contains($0.id) })
            })
        }
        return actions
    }

    func closeOthersAction(for tab: Tab) -> TabAction? {
        let group = tab.group?.id
        let shown = Set(pages(with: tab).map(\.id))
        let others = tabs.filter {
            $0.owner == tab.owner && !shown.contains($0.id) && $0.pin == nil && $0.group?.id == group
        }
        guard !others.isEmpty else { return nil }
        return TabAction(group == nil ? "Close Other Tabs" : "Close Others in Group", "rectangle.stack.badge.minus", destructive: true) {
            guard tab.browser === self, tab.pin == nil, tab.group?.id == group else { return }
            self.closeWithUndo(others.filter { $0.pin == nil && $0.group?.id == group })
        }
    }
}

struct TabRename: ViewModifier {
    @Binding var tab: Tab?
    @State private var name = ""

    func body(content: Content) -> some View {
        content.onChange(of: tab?.id) { name = tab?.nickname ?? "" }
            .alert("Rename Tab", isPresented: Binding(get: { tab != nil }, set: { if !$0 { tab = nil } }),
                   presenting: tab) { target in
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    target.nickname = clean.isEmpty ? nil : clean
                    target.browser?.tabChanged(target)
                }
            }
    }
}

/// A held row leaves the page in front alone. A private page always opens
/// another private tab, even if it was the last private tab.
struct OpenInNewTab: View {
    let browser: Browser
    let url: URL
    let source: Tab?

    var body: some View {
        Button("Open in New Tab", systemImage: "plus.square.on.square") {
            guard source == nil || source?.browser === browser else { return }
            browser.newTab(url: url, private: source?.isPrivate == true, select: false, after: source)
        }
    }
}

/// WebKit on iOS has no public per-tab audio switch. Offer it for audio and
/// video in the main document: what is heard, and what it muted, as long as
/// that plays on. A popup shares its opener's controller, so route each
/// change by the web view that sent it.
final class MediaRelay: NSObject, WKScriptMessageHandler {
    static let name = "edenPlayback"
    weak var browser: Browser?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let state = message.body as? String,
              let browser, let page = message.webView else { return }
        // Open in New Tab keeps the preview's live web view. Playback
        // already under way there may not change again after the handoff.
        let preview = browser.peek?.tab
        let tab = preview?.shows(page) == true ? preview : browser.tabs.first { $0.shows(page) }
        tab?.mediaMuted = state == "idle" ? nil : state == "muted"
    }

    /// Whether `m` is heard. Many sites have a video turning over in silence,
    /// so one that is muted or has no soundtrack isn't.
    static let heard = "m => !m.paused && !m.ended && !m.muted && m.volume > 0 && m.audioTracks?.length > 0"

    static let script = """
    (() => {
      const heard = \(heard);
      const all = () => Array.from(document.querySelectorAll('audio,video'));
      // What was muted from its tab, never what the site mutes itself: only
      // this shows as muted, and only this is turned up again.
      const hushed = new WeakSet();
      let last = 'idle';
      function update() {
        const media = all();
        // Turned up again in the page's own player.
        for (const item of media) if (!item.muted) hushed.delete(item);
        const state = media.some(heard) ? 'playing'
          : media.some(m => hushed.has(m) && !m.paused && !m.ended) ? 'muted' : 'idle';
        if (state !== last) {
          last = state;
          window.webkit.messageHandlers.edenPlayback.postMessage(state);
        }
      }
      for (const event of ['playing', 'pause', 'ended', 'emptied', 'volumechange'])
        document.addEventListener(event, update, true);
      // A soundtrack can turn up after its video has begun.
      document.addEventListener('timeupdate', ({ target }) => { if (last !== 'playing' && heard(target)) update(); }, true);
      globalThis.edenMute = muted => {
        for (const item of all().filter(m => muted ? heard(m) : hushed.has(m))) {
          if (muted) hushed.add(item);
          item.muted = muted;
        }
        update();
      };
    })();
    """
}
