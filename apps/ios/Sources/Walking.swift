import EdenCore
import SwiftUI
import UIKit

/// Walking from one tab to the next with a sideways swipe on the bar: the
/// page follows the finger, as a picture taken the moment the finger sets
/// off (Tab.now), with the next or the last tab's page beside it. Let go far
/// enough, or fast enough, and that tab lands in front; otherwise the page
/// springs back. Past the last tab is a new one; before the first, the page
/// only gives a little.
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
    /// What the pill names while the walk is far enough to land somewhere
    /// else: set only as it changes, so the bar isn't laid out again for
    /// every point the finger moves.
    private(set) var heading: String?
    /// The page in front, as it was the moment the walk began.
    @ObservationIgnored private(set) var picture: UIImage?
    /// The tab the walk began from, and those either side of it then.
    @ObservationIgnored private(set) var from: Tab?
    @ObservationIgnored private(set) var next: Tab?
    @ObservationIgnored private(set) var last: Tab?
    /// Counts the walks, so a spring back still finishing never ends the
    /// walk a finger has begun since.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private weak var browser: Browser?

    /// The pages step aside for their pictures: the live page is hidden.
    var walking: Bool { phase != .idle }

    /// A walk set off from the tab in front: false where there is nowhere to
    /// walk (a pin's own page), or while one is landing.
    func begin(in browser: Browser) -> Bool {
        guard phase != .landing, let tab = browser.active else { return false }
        let row = tab.isPrivate ? browser.privateTabs : browser.looseTabs
        guard let index = row.firstIndex(where: { $0.id == tab.id }) else { return false }
        generation += 1
        // Caught springing back: the same picture goes on from where it is.
        if phase != .settling || from !== tab {
            picture = tab.now()
        }
        self.browser = browser
        from = tab
        next = row.indices.contains(index + 1) ? row[index + 1] : nil
        last = index > 0 ? row[index - 1] : nil
        phase = .following
        Feel.cross.prepare()
        return true
    }

    /// Whether walking on past the last tab makes a new one: not from a tab
    /// with no page, which would only pile empty tabs up.
    private var opensNew: Bool { from?.url != nil }

    /// The finger `moved` points sideways, the page `width` wide.
    func move(_ moved: CGFloat, width: CGFloat) {
        guard phase == .following else { return }
        // Past either end where there is nothing, the page gives, and comes
        // back.
        let open = moved < 0 ? next != nil || opensNew : last != nil
        let now = open ? moved : moved * Metrics.walkGive
        if (abs(now) > width * Metrics.walkCommit) != (abs(offset) > width * Metrics.walkCommit) {
            Feel.cross.play()
        }
        offset = now
        let named = name(width: width)
        if named != heading { heading = named }
    }

    /// The finger let go at `speed` points a second: the next tab lands in
    /// front if the walk, carried on by the throw, passes Metrics.walkLand
    /// of the page the way it went; otherwise the page springs back.
    func end(speed: CGFloat, width: CGFloat) {
        guard phase == .following else { return }
        let forward = offset < 0
        let there = forward ? next : last
        let open = there != nil || (forward && opensNew)
        let landingAt = offset + speed * Metrics.walkThrow
        guard open, abs(landingAt) > width * Metrics.walkLand, (landingAt < 0) == forward else {
            settle(speed: speed)
            return
        }
        let end = (forward ? -1 : 1) * (width + Metrics.walkGap)
        let walk = generation
        phase = .landing
        heading = nil
        Feel.land.prepare()
        withAnimation(Motion.thrown(velocity: speed, distance: end - offset)) {
            offset = end
        } completion: { [weak self] in
            guard let self, self.generation == walk else { return }
            // The landed picture is the whole page already: the live page
            // takes its place without a motion of its own.
            var now = Transaction()
            now.disablesAnimations = true
            withTransaction(now) {
                if let there {
                    self.browser?.select(there)
                } else {
                    self.browser?.newTab(private: self.from?.isPrivate ?? false)
                }
                Feel.land.play()
                self.finish()
            }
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
        guard phase != .idle, phase != .landing else { return }
        generation += 1
        finish()
    }

    private func settle(speed: CGFloat) {
        let walk = generation
        phase = .settling
        heading = nil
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
        offset = 0
        heading = nil
        picture = nil
        from = nil
        next = nil
        last = nil
    }

    /// The tab a walk this far would land on, or a new one.
    private func name(width: CGFloat) -> String? {
        guard abs(offset) > width * Metrics.walkCommit else { return nil }
        if offset < 0 {
            if let next { return Address.label(for: next, empty: "New Tab") }
            return opensNew ? "New Tab" : nil
        }
        return last.map { Address.label(for: $0, empty: "New Tab") }
    }

    /// For VoiceOver and the like, which can't swipe the bar: straight to
    /// the next tab or the last, where a walk would land.
    func step(_ step: Int, in browser: Browser) {
        guard phase == .idle, let tab = browser.active else { return }
        let row = tab.isPrivate ? browser.privateTabs : browser.looseTabs
        guard let index = row.firstIndex(where: { $0.id == tab.id }),
              row.indices.contains(index + step) else { return }
        browser.select(row[index + step])
    }
}

/// The pages while they are walked: the one in front following the finger,
/// the one it is walking to beside it, the backdrop between, all in one
/// frame that steps back from the screen a little and rounds its corners as
/// the page leaves it, and comes home square, so the edge between two pages
/// reads as an edge. Laid over the page's own rect, so the picture is where
/// the page was.
struct WalkStage: View {
    let walk: Walk
    let browser: Browser
    /// What the status bar covers, which a start page keeps clear of as it
    /// does in place (TabContent), so it doesn't move as the walk lands.
    let top: CGFloat

    var body: some View {
        GeometryReader { geo in
            WalkPages(offset: walk.offset, size: geo.size, walk: walk, browser: browser, top: top)
        }
        // The page's own rect: under the status bar and the bar, within the
        // sides as the page is.
        .ignoresSafeArea(edges: [.top, .bottom])
        .background(Palette.backdrop.ignoresSafeArea())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The pages at `offset`, worked out on every frame of a motion: left to
/// SwiftUI, a page let go jumped to where it was going and only faded
/// there, and the step back eased over the whole throw rather than its end.
private struct WalkPages: View, Animatable {
    var offset: CGFloat
    let size: CGSize
    let walk: Walk
    let browser: Browser
    let top: CGFloat
    @Environment(\.colorScheme) private var scheme

    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    var body: some View {
        let reach = size.width + Metrics.walkGap
        // Nothing at rest, and nothing again once the next page has come
        // home, so the landed picture is already the whole page.
        let away = min(1, min(abs(offset), max(0, reach - abs(offset))) / Metrics.walkEase)
        let isPrivate = walk.from?.isPrivate ?? false
        ZStack {
            if offset < 0 {
                still(walk.next, private: isPrivate)
                    .offset(x: reach + offset)
            } else if offset > 0, let last = walk.last {
                still(last, private: isPrivate)
                    .offset(x: -reach + offset)
            }
            Group {
                if let picture = walk.picture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height, alignment: .top)
                        .clipped()
                } else {
                    still(walk.from, private: isPrivate)
                }
            }
            .offset(x: offset)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: Radius.walking * away, style: .continuous))
        .scaleEffect(1 - Metrics.walkShrink * away)
    }

    /// A tab as it last showed: its card's picture, or its start page for a
    /// tab with no page (or a new one), or its name on the ground.
    @ViewBuilder private func still(_ tab: Tab?, private isPrivate: Bool) -> some View {
        if let tab, tab.url != nil {
            ZStack {
                Palette.ground
                if let snapshot = tab.snapshot {
                    Image(uiImage: snapshot)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height, alignment: .top)
                        .clipped()
                } else {
                    Text(Address.label(for: tab))
                        .font(.callout)
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
            }
            .frame(width: size.width, height: size.height)
        } else {
            StartPage(browser: browser, tab: tab, private: isPrivate)
                .safeAreaPadding(.top, top)
                // A private tab's start page is dark, as TabContent draws it.
                .environment(\.colorScheme, isPrivate ? .dark : scheme)
                .background(Palette.ground)
                .frame(width: size.width, height: size.height)
        }
    }
}
