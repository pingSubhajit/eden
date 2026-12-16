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
    /// How far the pages are walked sideways, in points.
    private(set) var offset: CGFloat = 0
    /// The pages are walked: the live page steps aside for their pictures.
    private(set) var walking = false
    /// The page in front, as it was the moment the walk began.
    private(set) var picture: UIImage?
    /// The tab the walk began from.
    @ObservationIgnored private(set) var from: Tab?
    /// Let go and on its way to land: a new walk waits for it.
    @ObservationIgnored private var landing = false
    @ObservationIgnored private weak var browser: Browser?

    /// The tabs walked through: the room the tab in front is in, as the
    /// deck shows it, pins left out.
    private func room(_ tab: Tab) -> [Tab] {
        guard let browser else { return [] }
        return tab.isPrivate ? browser.privateTabs : browser.looseTabs
    }

    /// The tab `step` along from where the walk began: 1 the next, -1 the
    /// last. Nil past either end.
    func neighbour(_ step: Int) -> Tab? {
        guard let from else { return nil }
        let row = room(from)
        guard let index = row.firstIndex(where: { $0.id == from.id }) else { return nil }
        let there = index + step
        return row.indices.contains(there) ? row[there] : nil
    }

    /// A walk set off from the tab in front: false where there is nowhere to
    /// walk, a pin's own page, or a walk still landing.
    func begin(in browser: Browser) -> Bool {
        guard !landing, let tab = browser.active else { return false }
        self.browser = browser
        guard room(tab).contains(where: { $0.id == tab.id }) else { return false }
        from = tab
        picture = tab.now()
        walking = true
        Feel.cross.prepare()
        return true
    }

    /// The finger `moved` points sideways, the screen `width` wide.
    func move(_ moved: CGFloat, width: CGFloat) {
        guard walking, !landing else { return }
        // Before the first tab there is nothing: the page gives, and comes
        // back. Past the last there is a new one.
        let next = moved < 0 || neighbour(-1) != nil ? moved : moved * Metrics.walkGive
        if (abs(next) > width * Metrics.walkCommit) != (abs(offset) > width * Metrics.walkCommit) {
            Feel.cross.play()
        }
        offset = next
    }

    /// The finger let go, `moved` points along at `speed` points a second:
    /// the next tab lands in front if the walk, carried on by the throw,
    /// passes half the screen the way it went; otherwise the page springs
    /// back.
    func end(_ moved: CGFloat, speed: CGFloat, width: CGFloat) {
        guard walking, !landing else { return }
        let forward = offset < 0
        let there = neighbour(forward ? 1 : -1)
        let open = there != nil || forward
        let landingAt = offset + speed * Metrics.walkThrow
        guard open, abs(landingAt) > width / 2, (landingAt < 0) == forward else {
            withAnimation(Motion.thrown(velocity: speed, distance: -offset)) {
                offset = 0
            } completion: { [weak self] in
                self?.finish()
            }
            return
        }
        let end = (forward ? -1 : 1) * (width + Metrics.walkGap)
        landing = true
        Feel.land.prepare()
        withAnimation(Motion.thrown(velocity: speed, distance: end - offset)) {
            offset = end
        } completion: { [weak self] in
            guard let self else { return }
            // The landed picture is the whole screen already: the live page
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
                self.landing = false
                self.finish()
            }
        }
    }

    /// Given up without landing, a hold having opened the page menu: the
    /// page springs back.
    func cancel() {
        guard walking, !landing else { return }
        // Held as landing, so the finger lifting after doesn't end it again.
        landing = true
        withAnimation(Motion.settle) {
            offset = 0
        } completion: { [weak self] in
            self?.landing = false
            self?.finish()
        }
    }

    /// The live page again.
    private func finish() {
        offset = 0
        walking = false
        picture = nil
        from = nil
    }

    /// What the pill names while the walk is far enough to land somewhere
    /// else: the tab it would land on, or a new one.
    func heading(width: CGFloat) -> String? {
        guard walking, abs(offset) > width * Metrics.walkCommit else { return nil }
        if offset < 0 {
            return neighbour(1).map { Address.label(for: $0, empty: "New Tab") } ?? "New Tab"
        }
        return neighbour(-1).map { Address.label(for: $0, empty: "New Tab") }
    }
}

/// The pages while they are walked: the one in front following the finger,
/// the one it is walking to beside it, and between them the backdrop. Both
/// step back from the screen a little and round their corners as they
/// leave it, and come home square, so the edge between two pages reads as
/// an edge.
struct WalkStage: View {
    let walk: Walk
    let browser: Browser
    /// What the status bar covers, which a start page keeps clear of as it
    /// does in place (TabContent), so it doesn't move as the walk lands.
    let top: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let reach = width + Metrics.walkGap
            let offset = walk.offset
            // Nothing at rest, and nothing again once the next page has come
            // home, so the landed picture is already the whole screen.
            let away = min(1, min(abs(offset), max(0, reach - abs(offset))) / Metrics.walkEase)
            ZStack {
                if offset < 0 {
                    still(walk.neighbour(1), private: walk.from?.isPrivate ?? false)
                        .offset(x: reach + offset)
                } else if offset > 0, let last = walk.neighbour(-1) {
                    still(last, private: last.isPrivate)
                        .offset(x: -reach + offset)
                }
                Group {
                    if let picture = walk.picture {
                        Image(uiImage: picture)
                            .resizable()
                            .scaledToFill()
                            .frame(width: width, height: geo.size.height, alignment: .top)
                            .clipped()
                    } else {
                        still(walk.from, private: walk.from?.isPrivate ?? false)
                    }
                }
                .offset(x: offset)
            }
            .frame(width: width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: Radius.walking * away, style: .continuous))
            .scaleEffect(1 - Metrics.walkShrink * away)
            .background(Palette.backdrop)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .clipped()
                } else {
                    Text(Address.label(for: tab))
                        .font(.callout)
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
            }
        } else {
            StartPage(browser: browser, tab: tab)
                .safeAreaPadding(.top, top)
                // A private tab's start page is dark, as TabContent draws it.
                .environment(\.colorScheme, isPrivate ? .dark : scheme)
                .background(Palette.ground)
        }
    }
}
