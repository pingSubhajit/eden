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
                              library: SpaceLibrary(file: nil, store: defaults), stores: WebsiteStores(settings: defaults),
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

    @Test func aWalkNamesWhereItWouldLandAndLandsPastHalfWay() async throws {
        let (browser, tabs) = try browser()
        let walk = Walk()
        #expect(walk.begin(in: browser))
        #expect(walk.next === tabs[2] && walk.previous === tabs[0])
        walk.move(-width / 4, width: width)
        #expect(walk.heading == nil)
        walk.move(-width / 2.5, width: width)
        #expect(walk.heading == "c.example")
        // Let go at rest under half way: back where it was.
        walk.end(speed: 0, width: width)
        try await settled(walk)
        #expect(walk.phase == .idle)
        #expect(browser.activeID == tabs[1].id)
        // Taken past half way: it lands on the next.
        #expect(walk.begin(in: browser))
        walk.move(-width * 0.6, width: width)
        walk.end(speed: 0, width: width)
        try await settled(walk)
        #expect(walk.phase == .idle)
        #expect(browser.activeID == tabs[2].id)
    }

    @Test func aFlickLandsFromLessThanHalfWay() async throws {
        let (browser, tabs) = try browser()
        let walk = Walk()
        #expect(walk.begin(in: browser))
        walk.move(width / 5, width: width)
        walk.end(speed: 2000, width: width)
        try await settled(walk)
        #expect(browser.activeID == tabs[0].id)
    }

    @Test func beforeTheFirstAndPastAnEmptyTabThePageOnlyGives() async throws {
        let (browser, tabs) = try browser()
        browser.select(tabs[0])
        let walk = Walk()
        #expect(walk.begin(in: browser))
        walk.move(width / 2, width: width)
        #expect(walk.offset == width / 2 * Metrics.walkGive)
        walk.end(speed: 2000, width: width)
        try await settled(walk)
        #expect(browser.activeID == tabs[0].id)

        // A tab with no page last in the row: no other new one past it.
        let empty = browser.newTab()
        let walkOn = Walk()
        #expect(walkOn.begin(in: browser))
        #expect(walkOn.next == nil && walkOn.previous === tabs[2])
        walkOn.move(-width / 2, width: width)
        #expect(walkOn.offset == -width / 2 * Metrics.walkGive)
        #expect(walkOn.heading == nil)
        // Something else putting a tab in front ends it at once.
        browser.select(tabs[1])
        walkOn.abandon()
        #expect(walkOn.phase == .idle && !walkOn.walking)
        #expect(browser.tabs.contains { $0 === empty })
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
