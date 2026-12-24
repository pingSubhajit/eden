import XCTest
@testable import EdenCore

final class SpaceThemeTests: XCTestCase {
    func testHitTestingOverlappingHandlesPrefersNearestThenSelected() {
        let handles = [CGPoint(x: 30, y: 40), CGPoint(x: 46, y: 40)]
        XCTAssertEqual(ThemePoint.hit(handles[1], positions: handles, selected: 0), 1)
        XCTAssertEqual(ThemePoint.hit(CGPoint(x: 38, y: 40), positions: handles, selected: 1), 1)
        XCTAssertNil(ThemePoint.hit(.zero, positions: handles, selected: 1))
    }

    func testCustomSolidAndHarmoniesSurviveSync() throws {
        var space = Space.first()
        space.moveColour(0, to: ThemePoint(hue: 170, radius: 0.61))
        XCTAssertEqual(space.themeColours.count, 1)
        XCTAssertEqual(space.gradient?.colours.count, 2)
        XCTAssertEqual(space.lookName, "Custom colour")
        space.applyHarmony(.opposite)
        XCTAssertEqual(space.themeColours.count, 2)
        space.applyHarmony(.triangle)
        space.moveColour(2, to: ThemePoint(hue: 270, radius: 0.5))
        XCTAssertEqual(space.themeColours.count, 3)
        XCTAssertEqual(ThemePoint(hex: space.themeColours[0]).hue, 30, accuracy: 1)
        space.setThemeOpacity(0.71)
        space.setGrain(11, texture: .tweed)
        let data = try SpacesFile.encode([space])
        let stored = try SpacesFile.decode(data)
        let items = SyncItems.spaces(stored)
        let copied = SyncItems.applySpaces(items, to: [.first()], profile: Space.personalProfileID, home: Space.firstID)
        XCTAssertEqual(copied, [space])
        XCTAssertEqual(copied.first?.themeHarmony, .triangle)
        XCTAssertEqual(copied.first?.themeGrain, 11)
        XCTAssertEqual(copied.first?.themeOpacity, 0.71)
        XCTAssertEqual(copied.first?.gradient?.texture, .tweed)
        space.removeColour(1)
        XCTAssertNil(space.themeHarmony)
        space.removeColour(1)
        XCTAssertEqual(space.themeColours.count, 1)
        space.removeColour(0)
        XCTAssertNil(space.look)
        XCTAssertNil(space.strength)
    }

    func testOldStrengthAndGrainStillRenderAndBrokenValuesFallBack() throws {
        let json = #"{"colours":["112233","445566"],"opacity":5,"grain":true,"grainStep":80,"texture":"unknown","harmony":"new"}"#
        let gradient = try JSONDecoder().decode(SpaceGradient.self, from: Data(json.utf8))
        XCTAssertEqual(gradient, SpaceGradient(colours: ["112233", "445566"], grain: true))
        var space = Space.first()
        space.gradient = gradient
        space.strength = .rich
        for dark in [true, false] {
            XCTAssertEqual(SpaceWash(space).opacity(dark: dark), SpaceStrength.rich.opacity(dark: dark))
            XCTAssertEqual(gradient.noiseOpacity(strength: .rich, dark: dark), SpaceStrength.rich.grain(dark: dark))
        }
        space.setThemeOpacity(-1)
        XCTAssertEqual(SpaceWash(space).opacity(dark: false), 0)
        space.setThemeOpacity(2)
        XCTAssertEqual(SpaceWash(space).opacity(dark: true), SpaceStrength.bold.opacity(dark: true))
        space.setGrain(0)
        XCTAssertEqual(space.gradient?.grain, false)
    }

    func testChangingOneStopOfAnExistingGradientDoesNotMoveItsNeighbours() {
        var space = Space.first()
        space.chooseLook(.preset(3))
        let stops = space.themeColours
        space.moveColour(1, to: ThemePoint(hue: 40, radius: 0.3))
        XCTAssertEqual(space.themeColours.first, stops.first)
        XCTAssertNotEqual(space.themeColours[1], stops[1])
        XCTAssertEqual(space.themeColours.last, stops.last)
        // At no opacity the new colour would never show.
        space.setThemeOpacity(0)
        space.moveColour(1, to: ThemePoint(hue: 90, radius: 0.5))
        XCTAssertGreaterThan(space.themeOpacity, 0)
    }
}
