import EdenCore
import SwiftUI
import UIKit
import WebKit

/// The live page follows the finger with a saved neighbour beside it.
/// Only a committed switch needs a fresh card for the departing page.
@MainActor @Observable
final class Walk {
    /// Where a walk is: none, under the finger, springing back, or landing
    /// on another tab.
    enum Phase {
        case idle, following, settling, landing
    }

    private(set) var phase = Phase.idle
    /// How far the pages are walked sideways, in points.
    private(set) var offset: CGFloat = 0
    /// Hold the neighbour through the return spring, whose model offset
    /// is already zero while the last frames are still on screen.
    private(set) var direction: CGFloat = 0
    /// Keep the last frame over WebKit until the new page has painted.
    private(set) var arrival: Arrival?

    struct Arrival: Identifiable {
        let id = UUID()
        let tab: Tab
        let url: URL
        let image: UIImage
    }

    /// The tab the walk began from, and those either side of it then: the
    /// next, and the one before.
    @ObservationIgnored private(set) var from: Tab?
    @ObservationIgnored private(set) var next: Tab?
    @ObservationIgnored private(set) var previous: Tab?
    /// Counts the walks, so a spring back still finishing never ends the
    /// walk a finger has begun since.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private weak var browser: Browser?

    var walking: Bool { phase != .idle }

    /// A group occupies one place in the main deck even when its members
    /// are scattered through the saved list. Walk only the open pages at
    /// this level. A closed member stays asleep until explicitly picked.
    private static func row(of tab: Tab, in browser: Browser) -> (tabs: [Tab], index: Int)? {
        let group = tab.group?.id
        var tabs = tab.isPrivate ? browser.privateTabs : browser.looseTabs.filter {
            !$0.putAway && $0.group?.id == group
        }
        if tab === browser.draft { tabs.append(tab) }
        return tabs.firstIndex(where: { $0.id == tab.id }).map { (tabs, $0) }
    }

    /// A walk set off from the tab in front: false where there is nowhere to
    /// walk (a pin's own page), or while one is landing.
    func begin(in browser: Browser) -> Bool {
        guard phase != .landing, let tab = browser.active, let (row, index) = Self.row(of: tab, in: browser) else {
            return false
        }
        generation += 1
        arrival = nil
        self.browser = browser
        from = tab
        next = row.indices.contains(index + 1) ? row[index + 1] : nil
        previous = index > 0 ? row[index - 1] : nil
        phase = .following
        return true
    }

    /// Whether walking on past the last tab makes a new one: not from a tab
    /// with no page, which would only pile empty tabs up.
    var opensNew: Bool { from?.url != nil }

    /// The finger `moved` points sideways, the page `width` wide.
    func move(_ moved: CGFloat, width: CGFloat) {
        guard phase == .following else { return }
        // Past either end where there is nothing, the page gives, and comes
        // back.
        let open = moved < 0 ? next != nil || opensNew : previous != nil
        let side: CGFloat = open && moved != 0 ? (moved < 0 ? -1 : 1) : 0
        if direction != side { direction = side }
        offset = open ? moved : moved * Metrics.walkGive
    }

    /// The finger let go at `speed` points a second: the next tab lands in
    /// front if the walk, carried on by the throw, passes Metrics.walkLand
    /// of the page the way it went; otherwise the page springs back. A new
    /// tab, walked on to past the last, is `opened`, to be typed in.
    func end(speed: CGFloat, width: CGFloat, opened: @escaping (Tab) -> Void) {
        guard phase == .following else { return }
        let forward = offset < 0
        let there = forward ? next : previous
        let open = there != nil || (forward && opensNew)
        let landingAt = offset + speed * Metrics.walkThrow
        guard open, abs(landingAt) > width * Metrics.walkLand, (landingAt < 0) == forward else {
            settle(speed: speed)
            return
        }
        let end = (forward ? -1 : 1) * (width + Metrics.walkGap)
        let walk = generation
        phase = .landing
        // Ask WebKit while the view is still attached. Never wait for the
        // picture to start moving, or draw one for a cancelled gesture.
        if let from {
            Task { @MainActor [weak from] in _ = await from?.capture() }
        }
        // Should the motion's end never be told, the walk still ends: the
        // live page can't stay hidden behind a picture.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, self.generation == walk, self.phase == .landing else { return }
            self.finish()
        }
        withAnimation(Motion.thrown(velocity: speed, distance: end - offset)) {
            offset = end
        } completion: { [weak self] in
            guard let self, self.generation == walk, self.phase == .landing else { return }
            // The landed picture is the whole page already: the live page
            // takes its place without a motion of its own.
            var now = Transaction()
            now.disablesAnimations = true
            var made: Tab?
            withTransaction(now) {
                // Only where the walk began is still in front, and what it
                // walked to still open: something else (another device, a
                // page opening a window) may have had its say meanwhile.
                if let browser = self.browser, let from = self.from, browser.active === from,
                   let (row, index) = Self.row(of: from, in: browser) {
                    if let there {
                        let target = index + (forward ? 1 : -1)
                        if row.indices.contains(target), row[target] === there {
                            if let url = there.url, there.failure == nil, let image = there.snapshot {
                                self.arrival = Arrival(tab: there, url: url, image: image)
                            }
                            browser.select(there)
                        }
                    } else if index == row.count - 1 {
                        let draft = browser.newTab(private: from.isPrivate)
                        draft.group = from.group
                        made = draft
                    }
                }
                self.finish()
            }
            // Out of the still transaction: the field rises on its own curve.
            if let made { opened(made) }
        }
    }

    /// Given up: the finger's touch taken away (a menu, a sheet), or a hold
    /// having opened the page menu. The page springs back.
    func cancel() {
        guard phase == .following else { return }
        settle(speed: 0)
    }

    /// Something else changed the tab in front mid-walk: the live page
    /// again at once, whatever the pictures were doing.
    func abandon() {
        if arrival?.tab !== browser?.active { arrival = nil }
        guard phase != .idle, phase != .landing else { return }
        generation += 1
        finish()
    }

    private func settle(speed: CGFloat) {
        let walk = generation
        phase = .settling
        withAnimation(Motion.thrown(velocity: speed, distance: -offset)) {
            offset = 0
        } completion: { [weak self] in
            guard let self, self.generation == walk else { return }
            self.finish()
        }
    }

    /// The live page again.
    private func finish() {
        phase = .idle
        direction = 0
        offset = 0
        from = nil
        next = nil
        previous = nil
    }

    func reveal(_ id: UUID) {
        guard arrival?.id == id else { return }
        arrival = nil
    }

    /// For VoiceOver and the like, which can't swipe the bar: straight to
    /// the next tab or the one before, where a walk would land.
    func step(_ step: Int, in browser: Browser) {
        guard phase == .idle, let tab = browser.active, let (row, index) = Self.row(of: tab, in: browser),
              row.indices.contains(index + step) else { return }
        let there = row[index + step]
        browser.select(there)
        UIAccessibility.post(notification: .announcement, argument: Address.label(for: there, empty: "New Tab"))
    }

    /// Whether there is a tab `step` along from the one in front to go to.
    func canStep(_ step: Int, in browser: Browser) -> Bool {
        guard let tab = browser.active, let (row, index) = Self.row(of: tab, in: browser) else { return false }
        return row.indices.contains(index + step)
    }
}

/// Keep the live page mounted in the same place in the view tree. Only
/// the transforms change while the finger moves. The neighbouring card
/// cannot receive a touch or a second VoiceOver focus.
struct WalkStage: ViewModifier {
    let walk: Walk
    let browser: Browser
    let top: CGFloat
    let covered: CGFloat
    let width: CGFloat

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!walk.walking)
            .offset(x: walk.offset)
            .background {
                if walk.walking {
                    GeometryReader { geo in
                        WalkNeighbour(walk: walk, browser: browser, size: geo.size, top: top, covered: covered)
                    }
                    .ignoresSafeArea(edges: [.top, .bottom])
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .modifier(WalkFrame(offset: walk.offset, reach: width + Metrics.walkGap))
            .background {
                if walk.walking { Palette.backdrop.ignoresSafeArea() }
            }
    }
}

private struct WalkFrame: ViewModifier, Animatable {
    var offset: CGFloat
    let reach: CGFloat

    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    func body(content: Content) -> some View {
        let away = min(1, min(abs(offset), max(0, reach - abs(offset))) / Metrics.walkEase)
        content
            .clipShape(RoundedRectangle(cornerRadius: Radius.walking * away, style: .continuous))
            .scaleEffect(1 - Metrics.walkShrink * away)
    }
}

private struct WalkNeighbour: View {
    let walk: Walk
    let browser: Browser
    let size: CGSize
    let top: CGFloat
    let covered: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let reach = size.width + Metrics.walkGap
        if walk.direction != 0 {
            let tab = walk.direction < 0 ? walk.next : walk.previous
            still(tab, private: walk.from?.isPrivate ?? false)
                .overlay(alignment: .bottom) { blur(tab) }
                .offset(x: -walk.direction * reach)
                .offset(x: walk.offset)
        }
    }

    @ViewBuilder private func blur(_ tab: Tab?) -> some View {
        if let tab, tab.url != nil, tab.failure == nil {
            WalkBlur(light: tab.isLight).frame(height: covered)
        }
    }

    /// A tab as it last showed: its card's picture, or its start page for a
    /// tab with no page (or a new one), or its name on the ground.
    @ViewBuilder private func still(_ tab: Tab?, private isPrivate: Bool) -> some View {
        if let tab, tab.url != nil {
            ZStack {
                Palette.ground
                // A page that never arrived isn't the one its card shows.
                if tab.failure == nil, let snapshot = tab.snapshot {
                    Image(uiImage: snapshot)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height, alignment: .top)
                        .clipped()
                        // Its own colour behind the clock, as it will have.
                        .overlay(alignment: .top) {
                            if let colour = tab.behindClock { Color(uiColor: colour).frame(height: top) }
                        }
                } else {
                    Text(Address.label(for: tab))
                        .font(.callout)
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
            }
            .frame(width: size.width, height: size.height)
        } else {
            StartPage(browser: browser, tab: tab, private: isPrivate, openDeck: { _ in })
                .safeAreaPadding(.top, top)
                // A private tab's start page is dark, as TabContent draws it.
                .environment(\.colorScheme, isPrivate ? .dark : scheme)
                .background(Palette.ground)
                .frame(width: size.width, height: size.height)
        }
    }
}

/// Match PageHost's blur, including when a light page is open in dark mode.
private struct WalkBlur: UIViewRepresentable {
    let light: Bool?

    func makeUIView(context: Context) -> LayeredBlur { LayeredBlur() }

    func updateUIView(_ view: LayeredBlur, context: Context) {
        let style: UIUserInterfaceStyle = light.map { $0 ? .light : .dark } ?? .unspecified
        if view.overrideUserInterfaceStyle != style { view.overrideUserInterfaceStyle = style }
    }
}

/// A newly attached web view can still be blank for a few frames. Ask
/// WebKit for one pixel after its next paint. Bound the wait in case the
/// web process stalls, and never hold up touches or a second swipe.
struct WalkArrival: View {
    let arrival: Walk.Arrival
    let walk: Walk
    let top: CGFloat
    let covered: CGFloat
    @State private var revealing = false

    var body: some View {
        GeometryReader { geo in
            Image(uiImage: arrival.image)
                .resizable()
                .scaledToFill()
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .clipped()
                .overlay(alignment: .top) {
                    if let colour = arrival.tab.behindClock { Color(uiColor: colour).frame(height: top) }
                }
        }
        .overlay(alignment: .bottom) { WalkBlur(light: arrival.tab.isLight).frame(height: covered) }
        .ignoresSafeArea(edges: [.top, .bottom])
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .opacity(revealing ? 0 : 1)
        .onDisappear { walk.reveal(arrival.id) }
        .task {
            for _ in 0..<30 {
                guard !Task.isCancelled else { return }
                if arrival.tab.isBuilt {
                    let page = arrival.tab.webView
                    if page.window != nil, !page.bounds.isEmpty, !page.isLoading {
                        let config = WKSnapshotConfiguration()
                        config.rect = CGRect(x: 0, y: 0, width: 1, height: 1)
                        config.afterScreenUpdates = true
                        _ = try? await page.takeSnapshot(configuration: config)
                        if !Task.isCancelled { reveal() }
                        return
                    }
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { reveal() }
        }
    }

    private func reveal() {
        guard !revealing else { return }
        withAnimation(.easeOut(duration: 0.12)) {
            revealing = true
        } completion: {
            walk.reveal(arrival.id)
        }
    }
}
