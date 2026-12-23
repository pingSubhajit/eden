import XCTest
@testable import EdenCore

final class SpaceThemeTests: XCTestCase {
    func testHitTestingOverlappingHandlesPrefersNearestThenSelected() {
        let handles = [CGPoint(x: 30, y: 40), CGPoint(x: 46, y: 40)]
        XCTAssertEqual(ThemePoint.hit(handles[1], positions: handles, selected: 0), 1)
        XCTAssertEqual(ThemePoint.hit(CGPoint(x: 38, y: 40), positions: handles, selected: 1), 1)
        XCTAssertNil(ThemePoint.hit(.zero, positions: handles, selected: 1))
    }

    func testRoundTripAroundTheColourField() {
        for hue in stride(from: -360.0, through: 360.0, by: 15) {
            let point = ThemePoint(hex: ThemePoint(hue: hue, radius: 0.6).hex)
            let difference = (point.hue - hue).truncatingRemainder(dividingBy: 360)
            XCTAssertLessThan(min(abs(difference), 360 - abs(difference)), 1)
            XCTAssertEqual(point.radius, 0.6, accuracy: 0.01)
        }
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

    func testSolidSwatchesKeepTheDialAndSlider() {
        for (step, opacity) in [(12, 0.43), (0, 0.43), (12, nil)] as [(Int, Double?)] {
            var space = Space.first()
            space.pickTheme(.preset(2))
            if step > 0 { space.setGrain(step, texture: .denim) }
            if let opacity { space.setThemeOpacity(opacity) }
            space.pickTheme(.colour(2))
            XCTAssertEqual(space.lookChoice, .colour(2))
            XCTAssertEqual(space.themeColours.count, 1)
            XCTAssertEqual(space.themeGrain, step)
            XCTAssertEqual(space.gradient?.texture, step == 0 ? nil : .denim)
            XCTAssertEqual(space.gradient?.opacity, opacity)
            space.pickTheme(.none)
            XCTAssertNil(space.look)
        }
    }

    func testOpacityChangesSmoothlyAcrossLegacyStrengths() throws {
        var space = Space.first()
        space.pickTheme(.preset(3))
        for dark in [true, false] {
            var previous: OKLab?
            for step in 0...100 {
                space.setThemeOpacity(Double(step) / 100)
                let gradient = try XCTUnwrap(space.gradient)
                let colour = try XCTUnwrap(gradient.mixed(strength: space.washStrength, dark: dark).first?.colour)
                if let previous {
                    XCTAssertLessThan(abs(colour.L - previous.L), 0.01)
                    XCTAssertLessThan(abs(colour.chroma - previous.chroma), 0.01)
                }
                previous = colour
            }
        }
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
    }
}
