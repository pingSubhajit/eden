import EdenCore
import AppKit
import XCTest
@testable import Eden

/// Darken pages that stay light leaves an office suite's editors (its
/// documents, spreadsheets and slides, all on one host) as their site made
/// them unless ⇧⌘D darkens the site: darkened, the spreadsheet refused to
/// edit a cell. On the model only: no page is loaded.
@MainActor
final class DuskEditorsTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "dusk-editors-\(getpid())", 1)
        super.setUp()
    }

    private let editors = "docs.google.com"
    private var savedOn = false
    private var savedSites: Any?

    override func setUp() async throws {
        savedOn = Dusk.shared.on
        savedSites = Store.settings.object(forKey: "dusk.sites")
        _ = NSApplication.shared
        Dusk.shared.on = true
        Dusk.shared.pause(false)
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    override func tearDown() async throws {
        Dusk.shared.choose(false, for: editors, native: nil)
        Dusk.shared.choose(true, for: "example.org", native: nil)
        Store.settings.set(savedSites, forKey: "dusk.sites")
        Dusk.shared.on = savedOn
        NSApp.appearance = nil
    }

    func testEditorsLeftAlone() throws {
        try XCTSkipUnless(Dusk.frameIsDark, "needs a dark frame")
        XCTAssertTrue(Dusk.leftAlone(editors))
        XCTAssertFalse(Dusk.leftAlone("example.org"))
        XCTAssertFalse(Dusk.leftAlone("google.com"))

        // Never measured, never darkened, not even as a private tab's page
        // seen light.
        XCTAssertFalse(Dusk.shared.unsure(editors))
        XCTAssertFalse(Dusk.shared.wanted(editors))
        XCTAssertNil(Dusk.shared.script(for: editors))
        XCTAssertNil(Dusk.shared.script(for: editors, light: true))

        // Any other site is still looked at, and darkened once seen light.
        XCTAssertTrue(Dusk.shared.unsure("example.org"))
        XCTAssertNotNil(Dusk.shared.script(for: "example.org", light: true))
    }

    func testShiftCommandDStillDarkensThem() throws {
        try XCTSkipUnless(Dusk.frameIsDark, "needs a dark frame")
        Dusk.shared.choose(true, for: editors, native: nil)
        XCTAssertTrue(Dusk.shared.wanted(editors), "⇧⌘D darkens the editors when asked")
        XCTAssertNotNil(Dusk.shared.script(for: editors))
        Dusk.shared.choose(false, for: editors, native: nil)
        XCTAssertFalse(Dusk.shared.wanted(editors), "and lets them go again")
        XCTAssertNil(Dusk.shared.sites[editors], "back to what is built in, nothing kept")
    }
}
