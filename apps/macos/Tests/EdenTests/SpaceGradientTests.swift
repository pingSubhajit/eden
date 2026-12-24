import AppKit
import EdenCore
import XCTest
@testable import Eden

@MainActor
final class SpaceGradientTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "space-gradient-\(getpid())", 1)
        super.setUp()
    }

    private let orange = "#F59E33", violet = "#9E66E6"

    // MARK: - colour

    /// The strongest wash must still leave enough contrast for tab titles.
    func testBoldIsStrongestAndKeepsTheChromeLegible() throws {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func luminance(_ c: (Double, Double, Double)) -> Double { 0.2126 * lin(c.0) + 0.7152 * lin(c.1) + 0.0722 * lin(c.2) }
        func ratio(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
        func over(_ base: (Double, Double, Double), _ top: (Double, Double, Double), _ alpha: Double) -> (Double, Double, Double) {
            (base.0 * (1 - alpha) + top.0 * alpha, base.1 * (1 - alpha) + top.1 * alpha, base.2 * (1 - alpha) + top.2 * alpha)
        }
        var picked = try SpaceGradient.swatches.map { try XCTUnwrap(OKLab(hex: $0.hex)).held }
        for hue in stride(from: 0.0, to: 360, by: 15) {
            for lightness in [OKLab.lightnessBand.lowerBound, OKLab.lightnessBand.upperBound] {
                picked.append(OKLab(lightness: lightness, chroma: OKLab.mostChroma, hue: hue).held)
            }
        }
        picked += try ["#000000", "#FFFFFF", "#FF0000", "#00FF00", "#0000FF", "#FFFF00"].map { try XCTUnwrap(OKLab(hex: $0)).held }
        // (ground, ink, Bold's quiet ink as alpha; dark?)
        for (ground, ink, quiet, dark) in [(0.955, 0.09, 0.66, false), (0.075, 0.93, 0.82, true)] {
            XCTAssertLessThan(SpaceStrength.vivid.opacity(dark: dark), SpaceStrength.bold.opacity(dark: dark))
            let shade = dark ? 1.0 : 0.0, g = (ground, ground, ground)
            for lab in picked {
                let colour = SpaceStrength.bold.tone(lab, dark: dark).srgb
                let lum = luminance(over(g, colour, SpaceStrength.bold.opacity(dark: dark)))
                let what = "bold, \(dark ? "dark" : "light"): \(colour)"
                XCTAssertGreaterThan(ratio(lum, luminance((ink, ink, ink))), 4.5, "ink, AA: \(what)")
                let washed = over(g, colour, SpaceStrength.bold.opacity(dark: dark))
                XCTAssertGreaterThan(ratio(lum, luminance(over(washed, (shade, shade, shade), quiet))), 3, "quiet ink: \(what)")
            }
        }
    }

    func testPickerSavesAndClearsOnlyTheAppearance() throws {
        _ = NSApplication.shared
        let original = Spaces.read()
        let browser = Browser(record: WindowRecord())
        let enabled = browser.prefs.usesSpaces
        defer {
            browser.closeAll()
            browser.prefs.usesSpaces = enabled
            Spaces.write(original)
        }
        browser.prefs.usesSpaces = true
        let id = browser.spaceID
        let menu = SpaceMenu.menu(for: browser)
        XCTAssertNil(menu.item(withTitle: "Colour"))
        XCTAssertNil(try XCTUnwrap(menu.item(withTitle: "Colour…")).submenu)
        browser.chooseLook(id, .colour(2))
        browser.chooseLook(id, .custom)
        XCTAssertEqual(browser.space.gradient, SpaceGradient.starting(from: 2))
        browser.editGradient(id) { $0.angle = 270; $0.grain = true }
        browser.setSpaceStrength(id, to: .rich)
        browser.chooseLook(id, .preset(3))
        XCTAssertEqual(browser.space.lookChoice, .preset(3))
        XCTAssertEqual(browser.space.lookName, "Dusk")
        let saved = browser.space
        XCTAssertEqual(saved.colour, 2)
        XCTAssertEqual(saved.gradient?.angle, 270)
        XCTAssertEqual(saved.gradient?.grain, true)
        XCTAssertEqual(saved.gradient?.colours.count, 3)
        XCTAssertEqual(saved.strength, .rich)
        XCTAssertEqual(Spaces.read().first { $0.id == id }, saved)

        let reopened = Browser(record: WindowRecord(space: id))
        defer { reopened.closeAll() }
        XCTAssertEqual(reopened.space, saved)
        browser.editGradient(id) { $0.colours.removeLast() }
        XCTAssertEqual(browser.space.lookChoice, .custom)
        XCTAssertEqual(reopened.space.gradient?.colours.count, 2)
        browser.setSpaceGradient(id, to: nil)
        XCTAssertEqual(reopened.space.look, .colour(2))
        browser.renameSpace(id, to: "Renamed")
        browser.restoreLook(saved)
        XCTAssertEqual(browser.space.name, "Renamed")
        XCTAssertEqual(reopened.space.gradient, saved.gradient)
        browser.chooseLook(id, .colour(4))
        XCTAssertEqual(browser.space.look, .colour(4))
        XCTAssertNil(browser.space.gradient)
        browser.chooseLook(id, .preset(1))
        browser.chooseLook(id, .none)
        let cleared = try XCTUnwrap(Spaces.read().first { $0.id == id })
        XCTAssertNil(cleared.gradient)
        XCTAssertNil(cleared.strength)
        XCTAssertEqual(cleared.lookChoice, .none)
    }

    func testSwipeBetweenGradientAndPlainAndNewSpace() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let enabled = browser.prefs.usesSpaces, spaces = browser.spaces
        let first = browser.spaceID
        let swipe = SpaceSwipe()
        let instant = Motion.instant
        Motion.instant = true
        let gradient = SpaceGradient(colours: [orange, violet], angle: 90, grain: true)
        let second = Space(id: UUID(), name: "Second", colour: 1, gradient: gradient, strength: .vivid)
        defer {
            Motion.instant = instant
            browser.spaceSwipe = 0
            browser.makingSpace = false
            browser.switchSpace(to: first)
            Session.erase(space: second.id)
            browser.spaces = spaces
            browser.prefs.usesSpaces = enabled
            browser.closeAll()
        }
        browser.prefs.usesSpaces = true
        browser.spaces = [Space(id: first, name: "First", colour: 0), second]
        browser.spaceSwipe = -browser.prefs.columnWidth / 2
        XCTAssertEqual(WindowWash.share(offset: browser.spaceSwipe, width: browser.prefs.columnWidth), 0.5)
        XCTAssertEqual(WindowWash.share(offset: 300, width: 200), 1)
        XCTAssertNil(browser.wash.look)
        XCTAssertEqual(browser.washToward(browser.spaceSwipeSide), SpaceWash(second))
        browser.spaceSwipe = 0
        XCTAssertEqual(browser.washToward(0), SpaceWash())
        swipe.slide(browser, to: 1, from: 0)
        XCTAssertEqual(browser.spaceID, second.id)
        XCTAssertEqual(browser.spaceSwipeOffset.toward, SpaceWash(second))
        XCTAssertEqual(browser.wash.look, .gradient(gradient))
        XCTAssertEqual(browser.wash.strength, .vivid)
        XCTAssertNil(browser.washToward(1).look)
        swipe.slide(browser, to: 2, from: 1)
        XCTAssertTrue(browser.makingSpace)
        XCTAssertNil(browser.wash.look)
        XCTAssertEqual(browser.washToward(1), SpaceWash(second))
        swipe.slide(browser, to: 1, from: 2)
        XCTAssertEqual(browser.wash.look, .gradient(gradient))
        browser.prefs.usesSpaces = false
        XCTAssertNil(browser.wash.look)
        XCTAssertNil(browser.washToward(-1).look)
    }
}
