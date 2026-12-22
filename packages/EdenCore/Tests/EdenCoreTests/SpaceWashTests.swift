import CoreGraphics
import EdenCore
import Foundation
import Testing

/// What the apps wash and tint their chrome with (SpaceWash, GroupColour,
/// Grain): the same numbers on every device. How the colours read against
/// the Mac's own greys is tested there (SpaceGradientTests, GroupLookTests).
struct SpaceWashTests {
    private let gradient = SpaceGradient(colours: ["#4285F5", "#F59E33"], angle: 90)

    @Test func aSpaceWithNoColourWashesWithNothingHoweverStrong() {
        var space = Space(id: UUID(), name: "Plain", colour: 0)
        space.strength = .bold
        #expect(SpaceWash(space) == SpaceWash())
        #expect(SpaceWash(space).strength == .subtle)
        space.colour = 1
        #expect(SpaceWash(space).look == .colour(1))
        #expect(SpaceWash(space).strength == .bold)
        space.gradient = gradient
        #expect(SpaceWash(space).look == .gradient(gradient), "its gradient before its colour")
    }

    /// The column and the ground each draw their share of one gradient, so
    /// it runs on unbroken from one to the other.
    @Test func twoPartsOfAWindowShareOneGradient() {
        let room = CGSize(width: 1000, height: 600)
        let left = gradient.ends(frame: CGRect(x: 0, y: 0, width: 250, height: 600), room: room)
        let right = gradient.ends(frame: CGRect(x: 250, y: 0, width: 750, height: 600), room: room)
        // Where the seam is along the whole, by either's own measure.
        let bySeamOfLeft = (1 - left.start.x) / (left.end.x - left.start.x)
        let bySeamOfRight = (0 - right.start.x) / (right.end.x - right.start.x)
        #expect(abs(bySeamOfLeft - bySeamOfRight) < 1e-9)
        #expect(abs(bySeamOfLeft - 0.25) < 1e-9)
    }

    @Test(arguments: [SpaceStrength.subtle, .rich, .vivid, .bold])
    func strongerIsMoreOfTheColourLightOrDark(_ strength: SpaceStrength) {
        #expect(strength.opacity(dark: true) > 0 && strength.opacity(dark: false) < 1)
        let colour = OKLab(r: 0.26, g: 0.52, b: 0.96)
        for dark in [false, true] {
            #expect(strength.tone(colour, dark: dark).chroma >= colour.chroma - 1e-9)
        }
    }

    @Test func aGroupsColourIsReadByNameAndAnUnknownOneIsStone() {
        for colour in GroupColour.allCases { #expect(GroupColour(synced: colour.rawValue) == colour) }
        #expect(GroupColour(synced: nil) == .stone)
        #expect(GroupColour(synced: "chartreuse") == .stone)
    }

    /// The grain is the same tile everywhere, premultiplied, and evenly
    /// lighter and darker, or it would tint what it lies on.
    @Test func theGrainIsNeutral() {
        let tile = Grain.pixels()
        #expect(tile.count == Grain.side * Grain.side * 4)
        #expect(tile == Grain.pixels())
        var light = 0, dark = 0
        for at in stride(from: 0, to: tile.count, by: 4) {
            #expect(tile[at] <= tile[at + 3])
            if tile[at] > 0 { light += Int(tile[at + 3]) } else { dark += Int(tile[at + 3]) }
        }
        #expect(abs(Double(light) / Double(dark) - 1) < 0.05)
    }
}
