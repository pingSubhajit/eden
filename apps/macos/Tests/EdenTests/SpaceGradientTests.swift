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

    private let blue = "#4285F5", orange = "#F59E33", violet = "#9E66E6"

    func testFewerThanTwoColoursIsTheColourAndMoreThanThreeAreThree() {
        var space = Space(id: UUID(), name: "One", colour: 1)
        space.gradient = SpaceGradient(colours: [blue])
        XCTAssertEqual(space.look, .colour(1))
        space.gradient = SpaceGradient(colours: [blue, "nonsense"])
        XCTAssertEqual(space.look, .colour(1))
        space.colour = 0
        XCTAssertNil(space.look, "no colour and no usable gradient: nothing, as before")
        space.gradient = SpaceGradient(colours: [blue, orange, violet, blue])
        XCTAssertEqual(space.gradient?.drawn.count, 3)
    }

    // MARK: - colour

    func testOKLabGoesBackToTheSameColour() {
        for hex in SpaceGradient.swatches.map(\.hex) + ["#000000", "#FFFFFF", "#FF0000", "#00FF00", "#0000FF", "#7F7F7F", blue] {
            XCTAssertEqual(OKLab(hex: hex)?.hex, hex.uppercased(), hex)
        }
        XCTAssertNil(OKLab(hex: "#12345"))
        XCTAssertNil(OKLab(hex: "#GGGGGG"))
        XCTAssertEqual(OKLab(hex: "ffffff")?.L ?? 0, 1, accuracy: 1e-4)
        XCTAssertEqual(OKLab(hex: "#000000")?.L ?? 1, 0, accuracy: 1e-4)
    }

    /// Ends are the colours themselves; the middle of blue to orange is as
    /// coloured as they are, where a plain mix in OKLab or sRGB goes grey.
    func testTheMiddleIsNoGreyerThanTheEnds() throws {
        let ends = SpaceGradient(colours: [blue, orange]).drawn
        let first = OKLab.along(ends, at: 0), last = OKLab.along(ends, at: 1)
        XCTAssertEqual(first.hex, ends[0].hex)
        XCTAssertEqual(last.hex, ends[1].hex)
        let middle = OKLab.along(ends, at: 0.5)
        XCTAssertGreaterThanOrEqual(middle.chroma, min(ends[0].chroma, ends[1].chroma) * 0.99)
        let plain = OKLab(L: (ends[0].L + ends[1].L) / 2, a: (ends[0].a + ends[1].a) / 2, b: (ends[0].b + ends[1].b) / 2)
        XCTAssertLessThan(plain.chroma, middle.chroma * 0.5, "a straight mix would have gone grey")
        // Lightness runs evenly from one to the other.
        var last0 = ends[0].L
        for step in 1...20 {
            let l = OKLab.along(ends, at: Double(step) / 20).L
            XCTAssertEqual(l - last0, (ends[1].L - ends[0].L) / 20, accuracy: 1e-9)
            last0 = l
        }
    }

    /// Neighbouring stops are close enough that SwiftUI's blend between
    /// them can't show as a band or a kink, for every preset.
    func testStopsAreEvenAndClose() {
        for (name, preset) in SpaceGradient.presets {
            let stops = preset.stops()
            XCTAssertEqual(stops.count, 24, name)
            XCTAssertEqual(stops.first?.location, 0)
            XCTAssertEqual(stops.last?.location, 1)
            let lab = (0..<24).map { OKLab.along(preset.drawn, at: Double($0) / 23) }
            for (a, b) in zip(lab, lab.dropFirst()) {
                let distance = ((a.L - b.L) * (a.L - b.L) + (a.a - b.a) * (a.a - b.a) + (a.b - b.b) * (a.b - b.b)).squareRoot()
                XCTAssertLessThan(distance, 0.03, name)
            }
        }
    }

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

    /// One line across the window: the column at the left edge shows the
    /// window's first stretch of it, not the whole of it squeezed in.
    func testItRunsAcrossTheWindow() {
        let room = CGSize(width: 1000, height: 600)
        let down = SpaceGradient(colours: [blue, orange], angle: 180)
        let whole = down.points(frame: CGRect(origin: .zero, size: room), room: room)
        XCTAssertEqual(whole.start.x, 0.5, accuracy: 1e-9); XCTAssertEqual(whole.start.y, 0, accuracy: 1e-9)
        XCTAssertEqual(whole.end.x, 0.5, accuracy: 1e-9); XCTAssertEqual(whole.end.y, 1, accuracy: 1e-9)
        let right = SpaceGradient(colours: [blue, orange], angle: 90)
        let column = right.points(frame: CGRect(x: 0, y: 0, width: 250, height: 600), room: room)
        XCTAssertEqual(column.start.x, 0, accuracy: 1e-9)
        XCTAssertEqual(column.end.x, 4, accuracy: 1e-9, "the column is a quarter of the way")
        let other = right.points(frame: CGRect(x: 750, y: 0, width: 250, height: 600), room: room)
        XCTAssertEqual(other.start.x, -3, accuracy: 1e-9, "the sidebar on the right shows the final quarter")
        XCTAssertEqual(other.end.x, 1, accuracy: 1e-9)
        // Diagonal: long enough that the window's far corners fall square
        // on the line's ends, as in CSS — the corners get the end colours.
        let diagonal = SpaceGradient(colours: [blue, orange], angle: 135).points(frame: CGRect(origin: .zero, size: room), room: room)
        let start = CGPoint(x: diagonal.start.x * room.width, y: diagonal.start.y * room.height)
        let end = CGPoint(x: diagonal.end.x * room.width, y: diagonal.end.y * room.height)
        let along = CGPoint(x: end.x - start.x, y: end.y - start.y)
        func t(_ p: CGPoint) -> Double { ((p.x - start.x) * along.x + (p.y - start.y) * along.y) / (along.x * along.x + along.y * along.y) }
        XCTAssertEqual(t(.zero), 0, accuracy: 1e-9)
        XCTAssertEqual(t(CGPoint(x: room.width, y: room.height)), 1, accuracy: 1e-9)
        XCTAssertEqual(diagonal.start.x + diagonal.end.x, 1, accuracy: 1e-9)
        // Off screen, with no window: the box is its own.
        let alone = down.points(frame: CGRect(x: 40, y: 40, width: 200, height: 100), room: .zero)
        XCTAssertEqual(alone.start.y, 0, accuracy: 1e-9); XCTAssertEqual(alone.end.y, 1, accuracy: 1e-9)
    }

    func testFoundInSettings() {
        XCTAssertTrue(SettingsIndex.find("gradient").contains { $0.id == "note.spaceGradient" })
        XCTAssertTrue(SettingsIndex.find("space colour").contains { $0.id == "note.spaceGradient" })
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
