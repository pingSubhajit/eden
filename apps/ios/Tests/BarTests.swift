import EdenCore
import Foundation
import Testing
import UIKit
@testable import Eden

/// The iPhone's bar folding as the page is read (BarTuck): it follows the
/// page point for point, settles to the nearer end, and stays open while
/// something holds it.
@MainActor
struct BarTests {
    @Test func changingThePageAppearanceKeepsTheToolbarBlur() throws {
        guard !UIAccessibility.isReduceTransparencyEnabled else { return }
        let stage = try #require(CardPictures.shared.stageInWindow())
        let host = PageHost()
        host.frame = stage.bounds
        host.overrideUserInterfaceStyle = .dark
        host.edges(top: 0, bottom: 80)
        stage.addSubview(host)
        defer { host.removeFromSuperview() }
        host.layoutIfNeeded()
        let blur = try #require(host.subviews.compactMap { $0 as? LayeredBlur }.first)
        let original = blur.animators
        try #require(!original.isEmpty)

        // A white page on a dark phone, then back to a dark page.
        for light in [true, false] {
            host.lightness(light)
            host.layoutIfNeeded()
            #expect(blur.traitCollection.userInterfaceStyle == (light ? .light : .dark))
            #expect(blur.animators.elementsEqual(original, by: { $0 === $1 }))
        }
    }

    @Test func buttonsFoldIntoThePillWithoutDriftingOutward() {
        for name: CGFloat in [60, 150, 400] {
            var last: CGFloat = 0
            for step in 0...44 {
                let bar = BarFold(width: 370, nameWidth: name, fold: CGFloat(step) / 44)
                let center = bar.offset + bar.height / 2
                if step >= 22 { #expect(bar.ink == 0) }
                #expect(center >= last)
                if step == 0 {
                    #expect(bar.inset - center - bar.height / 2 == Metrics.barGap)
                    #expect(bar.ink == 1)
                }
                if step == 44 {
                    #expect(center - bar.height / 2 >= bar.inset)
                    #expect(bar.ink == 0)
                }
                last = center
            }
        }
    }

    @Test func foldFollowsThePageAndSettlesToTheNearerEnd() {
        let tuck = BarTuck()
        tuck.follow(Metrics.foldTravel / 4)
        #expect(abs(tuck.fold - 0.25) < 0.001)
        tuck.rest()
        #expect(tuck.fold == 0)
        tuck.follow(Metrics.foldTravel * 0.75)
        tuck.rest()
        #expect(tuck.fold == 1)
        // Back up the page, it opens as far.
        tuck.follow(-Metrics.foldTravel / 2)
        #expect(abs(tuck.fold - 0.5) < 0.001)
        // Never past either end.
        tuck.follow(Metrics.foldTravel * 4)
        #expect(tuck.fold == 1)
        tuck.follow(-Metrics.foldTravel * 4)
        #expect(tuck.fold == 0)
    }

    /// The blur under the bar hears each move, on its spring or not, and
    /// where the fold is the moment it listens.
    @Test func theFoldIsToldAsItMoves() {
        let tuck = BarTuck()
        tuck.follow(Metrics.foldTravel)
        var heard: [(CGFloat, Bool)] = []
        tuck.foldMoved = { heard.append(($0, $1)) }
        #expect(heard.count == 1 && heard[0].0 == 1 && !heard[0].1)
        tuck.follow(-Metrics.foldTravel / 4)
        #expect(heard.last.map { !$0.1 } == true)
        tuck.untuck()
        #expect(heard.last.map { $0.0 == 0 && $0.1 } == true)
    }

    @Test func heldOrOpenedByHandItStaysOpen() {
        let tuck = BarTuck()
        tuck.follow(Metrics.foldTravel)
        tuck.held = true
        #expect(tuck.fold == 0)
        tuck.follow(Metrics.foldTravel)
        #expect(tuck.fold == 0)
        tuck.held = false
        tuck.follow(Metrics.foldTravel)
        #expect(tuck.fold == 1)
        // A tap opens it until a finger next takes the page.
        tuck.show()
        tuck.follow(Metrics.foldTravel)
        #expect(tuck.fold == 0)
        tuck.touched()
        tuck.follow(Metrics.foldTravel)
        #expect(tuck.fold == 1)
    }
}

/// Walking between tabs from the bar (Walk): where it gives, what the pill
/// names, and when letting go lands rather than springs back. No page is
/// on screen, so there is no picture, which the walk does without.
@MainActor
struct WalkTests {
    private let width: CGFloat = 400

    /// A browser of three tabs with pages, the middle one in front.
    private func browser() throws -> (Browser, [Tab]) {
        let name = "eden-walk-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let browser = Browser(history: History(file: "\(name).json", read: { _ in nil }),
                              bookmarks: BookmarkStore(file: folder.appendingPathComponent("bookmarks.json")),
                              settings: Settings(store: defaults),
                              library: SpaceLibrary(file: nil, store: defaults), pins: PinStore(file: nil, store: defaults),
                              stores: WebsiteStores(settings: defaults),
                              sessionFile: nil)
        let first = try #require(browser.active)
        first.load(try #require(URL(string: "https://a.example/")))
        let second = browser.newTab(url: URL(string: "https://b.example/"))
        let third = browser.newTab(url: URL(string: "https://c.example/"))
        browser.select(second)
        return (browser, [first, second, third])
    }

    /// What a walk let go comes to, once its motion is over.
    private func settled(_ walk: Walk) async throws {
        for _ in 0..<40 where walk.phase != .idle {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(walk.phase == .idle)
    }

    @Test func aSwipeSkipsHiddenMembersAndStaysInTheOpenGroup() async throws {
        let (browser, tabs) = try browser()
        let last = browser.newTab(url: URL(string: "https://d.example/"))
        let group = DeviceTabs.Group(id: UUID(), name: "Reading")
        browser.assign(group, to: [tabs[0], tabs[2]])
        let walk = Walk()

        // The deck shows [A, C] as a stack, followed by B and D.
        #expect(walk.begin(in: browser))
        #expect(walk.previous === tabs[1])
        walk.move(width * 0.7, width: width)
        walk.end(speed: 0, width: width) { _ in }
        try await settled(walk)
        #expect(browser.active === tabs[1])
        #expect(!walk.canStep(-1, in: browser))
        walk.step(1, in: browser)
        #expect(browser.active === last)

        browser.select(tabs[0])
        #expect(walk.begin(in: browser))
        #expect(walk.next === tabs[2])
        walk.move(-width * 0.7, width: width)
        walk.end(speed: 0, width: width) { _ in }
        try await settled(walk)
        #expect(browser.active === tabs[2])
        #expect(!walk.canStep(1, in: browser))
        walk.step(-1, in: browser)
        #expect(browser.active === tabs[0])
    }

    @Test func aSwipeNeverLandsInAnotherGroupAfterTheDragStarts() async throws {
        let (browser, tabs) = try browser()
        let walk = Walk()
        #expect(walk.begin(in: browser))
        walk.move(-width * 0.7, width: width)
        browser.assign(DeviceTabs.Group(id: UUID(), name: "Reading"), to: [tabs[2]])
        walk.end(speed: 0, width: width) { _ in }
        try await settled(walk)
        #expect(browser.active === tabs[1])
        #expect(browser.draft == nil)
    }

    @Test func walkingPastAClosedMemberMakesADraftInTheSameGroup() async throws {
        let (browser, tabs) = try browser()
        let group = DeviceTabs.Group(id: UUID(), name: "Reading")
        browser.assign(group, to: [tabs[1], tabs[2]])
        browser.closeWithUndo(tabs[2])
        let closed = browser.members(of: group.id).first(where: \.putAway)
        let resting = try #require(closed)
        let walk = Walk()
        #expect(!walk.canStep(1, in: browser))
        #expect(walk.begin(in: browser))
        #expect(walk.next == nil && walk.previous == nil)
        walk.move(-width * 0.7, width: width)
        walk.end(speed: 0, width: width) { _ in }
        try await settled(walk)
        #expect(resting.putAway)
        let draft = try #require(browser.draft)
        #expect(draft.group == group)
        walk.step(-1, in: browser)
        #expect(browser.active === tabs[1])
    }

    @Test func addressStaysStillForTheSameSiteAndReversesWithTheFinger() throws {
        let (browser, tabs) = try browser()
        tabs[2].load(try #require(URL(string: "https://b.example/another")))
        let walk = Walk()
        #expect(walk.begin(in: browser))
        let reach = width + Metrics.walkGap
        walk.move(-reach / 2, width: width)
        let next = AddressSlide(walk: walk, width: width)
        #expect(!next.changes(tabs[1]))
        walk.move(reach / 2, width: width)
        let previous = AddressSlide(walk: walk, width: width)
        #expect(previous.changes(tabs[1]))
        #expect(AddressSlide.progress(walk.offset / reach) == 0.5)
        #expect(previous.direction == -next.direction)
        #expect(AddressSlide.progress(-1) == 1)
        #expect(AddressSlide.progress(0) == 0)
    }

    @Test func aWalkBlendsContinuouslyAndLandsPastHalfWay() async throws {
        let (browser, tabs) = try browser()
        let walk = Walk()
        #expect(walk.begin(in: browser))
        #expect(walk.next === tabs[2] && walk.previous === tabs[0])
        walk.move(-width / 4, width: width)
        let slide = AddressSlide(walk: walk, width: width)
        let early = AddressSlide.progress(walk.offset / slide.reach)
        #expect(slide.target === tabs[2] && early > 0)
        walk.move(-width / 2.5, width: width)
        let later = AddressSlide.progress(walk.offset / slide.reach)
        #expect(later > early && later < 0.5)
        // Let go at rest under half way: back where it was.
        walk.end(speed: 0, width: width) { _ in }
        try await settled(walk)
        #expect(walk.phase == .idle)
        #expect(browser.activeID == tabs[1].id)
        // Taken past half way: it lands on the next.
        #expect(walk.begin(in: browser))
        walk.move(-width * 0.6, width: width)
        walk.end(speed: 0, width: width) { _ in }
        try await settled(walk)
        #expect(walk.phase == .idle)
        #expect(browser.activeID == tabs[2].id)
    }

    @Test func aFlickLandsFromLessThanHalfWay() async throws {
        let (browser, tabs) = try browser()
        let walk = Walk()
        #expect(walk.begin(in: browser))
        walk.move(width / 5, width: width)
        walk.end(speed: 2000, width: width) { _ in }
        try await settled(walk)
        #expect(browser.activeID == tabs[0].id)
    }

    /// Walked on past the last tab with a page, a new one, handed back to
    /// be typed in.
    @Test func pastTheLastANewTabIsOpenedToTypeIn() async throws {
        let (browser, tabs) = try browser()
        browser.select(tabs[2])
        let walk = Walk()
        #expect(walk.begin(in: browser))
        walk.move(-width * 0.6, width: width)
        var opened: Tab?
        walk.end(speed: 0, width: width) { opened = $0 }
        try await settled(walk)
        #expect(browser.tabs.count == 3)
        #expect(opened != nil && opened?.id == browser.activeID)
        #expect(opened?.url == nil)
    }

    @Test func beforeTheFirstAndPastAnEmptyTabThePageOnlyGives() async throws {
        let (browser, tabs) = try browser()
        browser.select(tabs[0])
        let walk = Walk()
        #expect(walk.begin(in: browser))
        walk.move(width / 2, width: width)
        #expect(walk.offset == width / 2 * Metrics.walkGive)
        walk.end(speed: 2000, width: width) { _ in }
        try await settled(walk)
        #expect(browser.activeID == tabs[0].id)

        // A tab with no page last in the row: no other new one past it.
        let empty = browser.newTab()
        let walkOn = Walk()
        #expect(walkOn.begin(in: browser))
        #expect(walkOn.next == nil && walkOn.previous === tabs[2])
        walkOn.move(-width / 2, width: width)
        #expect(walkOn.offset == -width / 2 * Metrics.walkGive)
        #expect(walkOn.direction == 0)
        // Something else putting a tab in front ends it at once.
        browser.select(tabs[1])
        walkOn.abandon()
        #expect(walkOn.phase == .idle && !walkOn.walking)
        #expect(!browser.tabs.contains { $0 === empty })
    }
}

/// The page's zoom into the deck (DeckDirector): how far a finger brings
/// it, where letting go lands it, and what comes in with it.
@MainActor
struct DeckZoomTests {
    private let travel = Metrics.liftTravel

    @Test func aLiftFollowsPointForPointThenGives() {
        #expect(DeckDirector.lifted(0) == 0)
        #expect(DeckDirector.lifted(-20) == 0)
        #expect(abs(DeckDirector.lifted(travel / 2) - 0.5) < 0.0001)
        #expect(DeckDirector.lifted(travel) == 1)
        // Past the end, a few points at most.
        let far = DeckDirector.lifted(travel * 3)
        #expect(far > 1 && far <= 1 + Metrics.liftGive / travel)
        #expect(DeckDirector.lifted(travel + 20) < far)
    }

    @Test func aPullComesBackPointForPoint() {
        #expect(DeckDirector.pulled(0) == 1)
        #expect(abs(DeckDirector.pulled(travel / 4) - 0.75) < 0.0001)
        #expect(DeckDirector.pulled(travel * 2) == 0)
        let up = DeckDirector.pulled(-100)
        #expect(up > 1 && up < 1 + Metrics.liftGive / travel)
    }

    /// The finger's speed decides; at rest, a third of the way opens and
    /// a third back closes.
    @Test func lettingGoLandsWhereTheFingerMeant() {
        let flick = Metrics.liftFlick / travel
        // From the page.
        #expect(!DeckDirector.endsOnDeck(0.25, velocity: 0, fromDeck: false))
        #expect(DeckDirector.endsOnDeck(0.35, velocity: 0, fromDeck: false))
        #expect(DeckDirector.endsOnDeck(0.15, velocity: flick * 1.5, fromDeck: false))
        #expect(!DeckDirector.endsOnDeck(0.9, velocity: -flick * 1.5, fromDeck: false))
        // A flick from barely off the page is a wobble, not a lift.
        #expect(!DeckDirector.endsOnDeck(0.02, velocity: flick * 1.5, fromDeck: false))
        // From the deck.
        #expect(DeckDirector.endsOnDeck(0.75, velocity: 0, fromDeck: true))
        #expect(!DeckDirector.endsOnDeck(0.65, velocity: 0, fromDeck: true))
        #expect(!DeckDirector.endsOnDeck(0.85, velocity: -flick * 1.5, fromDeck: true))
        // Nor a flick from barely off the deck.
        #expect(DeckDirector.endsOnDeck(0.98, velocity: -flick * 1.5, fromDeck: true))
        #expect(DeckDirector.endsOnDeck(0.3, velocity: flick * 1.5, fromDeck: true))
    }

    @Test func theHeadComesInOverTheMiddleOfTheWay() {
        #expect(DeckDirector.chrome(0.1) == 0)
        #expect(abs(DeckDirector.chrome(0.45) - 0.5) < 0.0001)
        #expect(DeckDirector.chrome(0.8) == 1)
        #expect(DeckDirector.chrome(1.04) == 1)
    }

    /// A lift sets off on the page, follows the finger, and let go short of
    /// a third, goes back; past it, lands on the deck.
    @Test func aLiftLetGoLandsAtAnEnd() async throws {
        let director = DeckDirector()
        let id = UUID()
        director.begin(hero: id, picture: UIImage(), band: .red)
        #expect(director.phase == .following && director.shown && director.hero == id)
        director.follow(0.2)
        #expect(director.progress == 0.2 && !director.deckSide)
        director.release(velocity: 0)
        try await settled(director)
        #expect(director.phase == .page && director.progress == 0 && director.hero == nil)

        director.begin(hero: id, picture: nil, band: nil)
        // No picture, nothing to grow: the deck fades in.
        #expect(director.hero == nil)
        director.follow(0.6)
        #expect(director.deckSide)
        director.release(velocity: 0)
        try await settled(director)
        #expect(director.phase == .deck && director.resting && director.progress == 1)
    }

    /// At rest on the deck, no card is the page's any more: walked away from
    /// it, Done mustn't grow a card off the screen.
    @Test func atRestNoCardIsThePages() async throws {
        let director = DeckDirector()
        director.begin(hero: UUID(), picture: UIImage(), band: .red)
        director.arrive()
        try await settled(director)
        #expect(director.resting && director.hero == nil)
    }

    /// A card pulled down a little and let go goes back into the deck, and
    /// one whose tab has gone meanwhile can't open: the deck stays, never
    /// stuck under a finger that has lifted.
    @Test func aPullLetGoGoesBackOrStays() async throws {
        let director = DeckDirector()
        director.begin(hero: nil, picture: nil, band: nil)
        director.arrive()
        try await settled(director)
        let stage = Stage()
        director.stage = stage
        let card = UUID()
        director.grab(card, band: nil)
        #expect(director.phase == .following && director.hero == card)
        director.follow(DeckDirector.pulled(30))
        director.release(velocity: 0)
        #expect(stage.chosen.isEmpty)
        try await settled(director)
        #expect(director.resting && director.hero == nil)

        // Pulled far, its tab gone: told, refused, back to the deck.
        stage.refuses = true
        director.grab(card, band: nil)
        director.follow(DeckDirector.pulled(Metrics.liftTravel * 0.8))
        director.release(velocity: 0)
        #expect(stage.chosen == [card])
        try await settled(director)
        #expect(director.resting)
    }

    /// Leaving grows the card the stage shows, and fades with none.
    @Test func leavingGrowsTheCardInSightOrFades() async throws {
        let director = DeckDirector()
        director.begin(hero: nil, picture: nil, band: nil)
        director.arrive()
        try await settled(director)
        let stage = Stage()
        director.stage = stage
        let tab = Tab(owner: .space(UUID()))
        stage.inSight = [tab.id]
        director.leave(to: tab, grows: true, velocity: 0)
        #expect(director.phase == .settling && director.hero == tab.id)
        try await settled(director)
        #expect(director.phase == .page && !director.shown && director.hero == nil)

        director.begin(hero: nil, picture: nil, band: nil)
        director.arrive()
        try await settled(director)
        stage.inSight = []
        director.leave(to: tab, grows: true, velocity: 0)
        #expect(director.hero == nil)
        try await settled(director)
        #expect(director.phase == .page)
    }

    /// A deck that comes after the zoom has begun, as SwiftUI builds it a
    /// moment later, is told at once where it is and what to lend.
    @Test func aDeckComingLateIsToldTheZoom() {
        let director = DeckDirector()
        let id = UUID()
        let picture = UIImage()
        director.begin(hero: id, picture: picture, band: .red)
        director.follow(0.4)
        let stage = Stage()
        director.stage = stage
        #expect(stage.last.hero == id && stage.last.picture === picture)
        #expect(stage.last.progress == 0.4 && !stage.last.resting)
    }

    /// A deck taken away under a finger pulling a card lets the zoom go back
    /// to the deck, rather than wait for the pull to end.
    @Test func aDeckGoneMidPullLetsGo() async throws {
        let director = DeckDirector()
        director.begin(hero: nil, picture: nil, band: nil)
        director.arrive()
        try await settled(director)
        director.grab(UUID(), band: nil)
        director.follow(0.5)
        director.dropped()
        try await settled(director)
        #expect(director.resting)
    }

    /// A card pulled down far and let go is picked, and its page grows out
    /// of it all the way, as the browser does on being told (leave).
    @Test func aPullFarOpensItsPage() async throws {
        let director = DeckDirector()
        director.begin(hero: nil, picture: nil, band: nil)
        director.arrive()
        try await settled(director)
        let tab = Tab(owner: .space(UUID()))
        let stage = Stage()
        stage.inSight = [tab.id]
        stage.tabs = [tab.id: tab]
        stage.director = director
        director.stage = stage
        director.grab(tab.id, band: nil)
        director.follow(DeckDirector.pulled(Metrics.liftTravel * 0.6))
        director.release(velocity: 0)
        #expect(stage.chosen == [tab.id])
        #expect(director.phase == .settling && director.hero == tab.id)
        try await settled(director)
        #expect(director.phase == .page && !director.shown)
    }

    /// Exactly on a line, letting go at rest doesn't cross it.
    @Test func theLinesThemselvesDontCommit() {
        let flick = Metrics.liftFlick / travel
        let floor = Metrics.liftFloor / travel
        #expect(!DeckDirector.endsOnDeck(Metrics.liftCommit, velocity: 0, fromDeck: false))
        #expect(!DeckDirector.endsOnDeck(Metrics.liftStay, velocity: 0, fromDeck: true))
        #expect(!DeckDirector.endsOnDeck(floor, velocity: flick * 1.5, fromDeck: false))
        #expect(DeckDirector.endsOnDeck(1 - floor, velocity: -flick * 1.5, fromDeck: true))
    }

    /// A deck that records what it is told and asked, and, given the
    /// director and the tabs, picks a card as the browser does.
    private final class Stage: DeckStage {
        var inSight: Set<Tab.ID> = []
        var refuses = false
        var chosen: [Tab.ID] = []
        var last = DeckZoom()
        var tabs: [Tab.ID: Tab] = [:]
        weak var director: DeckDirector?

        func zoomMoved(_ zoom: DeckZoom) { last = zoom }
        func shows(_ tab: Tab.ID) -> Bool { inSight.contains(tab) }
        func chose(_ tab: Tab.ID, velocity: CGFloat) -> Bool {
            chosen.append(tab)
            guard !refuses else { return false }
            director?.leave(to: tabs[tab], grows: true, velocity: velocity)
            return true
        }
    }

    private func settled(_ director: DeckDirector) async throws {
        for _ in 0..<60 where director.phase == .settling {
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}

/// The colour behind the clock, as the page's top says it in CSS.
struct ClockColourTests {
    @Test func cssColoursAreReadAndClearOnesLeftOut() throws {
        let orange = try #require(Tab.colour(css: "rgb(255, 102, 0)"))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        #expect(orange.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        #expect(abs(red - 1) < 0.001 && abs(green - 0.4) < 0.001 && blue == 0 && alpha == 1)
        // Mostly see-through is no colour to stand behind the clock.
        #expect(Tab.colour(css: "rgba(255, 255, 255, 0.2)") == nil)
        #expect(Tab.colour(css: "rgba(10, 20, 30, 0.9)") != nil)
        #expect(Tab.colour(css: "transparent") == nil)
        // A part that doesn't read is no colour, not the others moved along.
        #expect(Tab.colour(css: "rgba(255, x, 0, 1)") == nil)
    }
}
