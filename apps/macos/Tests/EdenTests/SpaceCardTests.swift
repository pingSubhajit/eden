import EdenCore
import AppKit
import XCTest
@testable import Eden

@MainActor
final class SpaceCardTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "space-card-\(getpid())", 1)
        super.setUp()
    }

    func testSidebarDraftPreviewsThenCreatesWithTheSameLook() throws {
        _ = NSApplication.shared
        let original = Spaces.read()
        let browser = Browser(record: WindowRecord())
        let enabled = browser.prefs.usesSpaces
        let look = browser.prefs.look
        defer {
            browser.closeAll()
            browser.prefs.usesSpaces = enabled
            Spaces.write(original)
        }
        browser.prefs.usesSpaces = true
        let current = browser.space
        let gradient = SpaceGradient(colours: ["094294", "028347"], angle: 120, grain: true)
        browser.makingSpace = true
        browser.spaceEditor?.draft.gradient = gradient
        browser.spaceEditor?.look = look == .light ? .dark : .light
        XCTAssertEqual(browser.wash.look, .gradient(gradient))
        XCTAssertEqual(browser.prefs.look, look)
        XCTAssertEqual(browser.space, current)
        browser.enter(current.id)
        XCTAssertNil(browser.spaceEditor)
        XCTAssertEqual(browser.wash, SpaceWash(current))
        XCTAssertEqual(browser.prefs.look, look)

        var made: Space?
        browser.afterSpaceCreated = { made = $0 }
        browser.makingSpace = true
        browser.spaceEditor?.draft.name = "  "
        browser.saveSpaceEditor()
        XCTAssertNil(made)
        XCTAssertTrue(browser.makingSpace)
        browser.spaceEditor?.draft.name = "  Garden  "
        browser.spaceEditor?.draft.gradient = gradient
        browser.spaceEditor?.draft.strength = .vivid
        browser.spaceEditor?.draft.sharesSignIns = false
        browser.saveSpaceEditor()
        let saved = try XCTUnwrap(made)
        XCTAssertEqual(saved.name, "Garden")
        XCTAssertEqual(saved.gradient, gradient)
        XCTAssertEqual(saved.strength, .vivid)
        XCTAssertEqual(saved.sharesSignIns, false)
        XCTAssertEqual(Spaces.read().first { $0.id == saved.id }, saved)
        XCTAssertNil(browser.spaceEditor)
        XCTAssertEqual(browser.spaceID, current.id)
    }

    func testEditingMergesWithChangesFromAnotherWindow() {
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
        browser.spaceEditor = SpaceEditor(browser: browser, original: browser.space)
        browser.spaceEditor?.draft.icon = "book"
        browser.spaceEditor?.draft.chooseLook(.preset(3))
        browser.renameSpace(browser.spaceID, to: "Changed elsewhere")
        browser.saveSpaceEditor()
        XCTAssertEqual(browser.space.name, "Changed elsewhere")
        XCTAssertEqual(browser.space.icon, "book")
        XCTAssertEqual(browser.space.lookChoice, .preset(3))
        XCTAssertNil(browser.spaceEditor)
    }

    /// ⌃1–⌃9 or the dot menu, with the card for a new space up: the card goes,
    /// and what it was asked to do with the space it would have made goes too.
    func testGoingToAnotherSpacePutsTheNewSpaceCardAway() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let oldUsesSpaces = browser.prefs.usesSpaces
        let oldSpaces = browser.spaces
        defer {
            browser.closeAll()
            browser.prefs.usesSpaces = oldUsesSpaces
            browser.spaces = oldSpaces
        }
        browser.prefs.usesSpaces = true
        let first = browser.spaceID
        let second = UUID()
        browser.spaces = [Space(id: first, name: "First", colour: 0),
                          Space(id: second, name: "Second", colour: 1)]
        browser.closeAll()
        browser.showRow([], active: nil)
        browser.newTab()

        var stale: Space?
        browser.afterSpaceCreated = { stale = $0 }
        browser.makingSpace = true
        browser.switchSpace(to: second)
        XCTAssertEqual(browser.spaceID, second)
        XCTAssertFalse(browser.makingSpace)
        XCTAssertNil(browser.afterSpaceCreated)

        // A later Create makes the space and goes there, as a fresh one does.
        browser.addSpace(named: "Third")
        let third = browser.spaces.last!
        XCTAssertEqual(third.name, "Third")
        XCTAssertEqual(browser.spaceID, third.id)
        XCTAssertNil(stale)

        // The space the card was made from, chosen again, puts the card away too.
        browser.makingSpace = true
        browser.switchSpace(to: third.id)
        XCTAssertEqual(browser.spaceID, third.id)
        XCTAssertFalse(browser.makingSpace)
    }
}
