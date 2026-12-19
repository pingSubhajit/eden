import EdenCore
import AppKit
import XCTest
@testable import Eden

final class FuzzyTests: XCTestCase {
    private func nearly(_ typed: String, _ text: String) -> Bool {
        Fuzzy.nearly(Array(typed.utf8), in: text.lowercased())
    }

    func testASlipFindsTheWordItMeant() {
        XCTAssertTrue(nearly("githb", "GitHub"), "a letter left out")
        XCTAssertTrue(nearly("gihtub", "github.com"), "two letters swapped")
        XCTAssertTrue(nearly("youtbe", "YouTube"))
        XCTAssertTrue(nearly("wikipeida", "wikipedia.org"))
        XCTAssertTrue(nearly("igthub", "github"), "the first two swapped")
        XCTAssertTrue(nearly("documantation", "Swift Documentation"), "two slips in a long word")
    }

    func testTooFarOrTooShortFindsNothing() {
        XCTAssertFalse(nearly("gti", "git"), "under four letters, no slips")
        XCTAssertFalse(nearly("xithub", "github"), "the first letter has to be right")
        XCTAssertFalse(nearly("gthbb", "github"))
        XCTAssertFalse(nearly("hello", "world wide web"))
    }

    func testLettersInOrderAbbreviate() {
        XCTAssertTrue(Fuzzy.abbreviates("dwn", "downloads"))
        XCTAssertFalse(Fuzzy.abbreviates("wnd", "downloads"))
        XCTAssertFalse(Fuzzy.abbreviates("dnw", "downloads"))
    }
}

@MainActor
final class AddressCommandTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "address-commands-\(getpid())", 1)
        super.setUp()
    }

    func testNoExtensionIsOfferedForAShortWordOrAnAddress() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        for typed in ["", "b", "example.com", "https://example.com"] {
            XCTAssertEqual(AddressCommand.extensions(typed, in: browser), [], typed)
        }
    }

    func testExtensionMatchesNamesAndLabelsAndKeepsTheButtonID() throws {
        guard #available(macOS 15.4, *) else { throw XCTSkip("Requires extension buttons") }
        let buttons = [
            Extensions.Button(id: "one", name: "Page Reader", label: "Dark mode", icon: nil, badge: "", enabled: true, pinned: false),
            Extensions.Button(id: "two", name: "Dark Reader: Plus", label: "", icon: nil, badge: "", enabled: true, pinned: true),
            Extensions.Button(id: "off", name: "Dark Reader", label: "", icon: nil, badge: "", enabled: false, pinned: true),
        ]
        let first = AddressCommand.extensionButton(id: "two", name: "Dark Reader: Plus")
        let second = AddressCommand.extensionButton(id: "one", name: "Page Reader")
        XCTAssertEqual(AddressCommand.extensions(" Da ", buttons: buttons), [first, second])
        XCTAssertEqual(AddressCommand.extensions("re dark", buttons: buttons), [second, first])
        XCTAssertEqual(AddressCommand.extensions("dark re", buttons: buttons, limit: 1), [first])
        XCTAssertEqual(AddressCommand.extensions("dark mode", buttons: buttons), [second])
        XCTAssertEqual(AddressCommand.extensions("d", buttons: buttons), [])
        let row = Suggestion.command(first)
        XCTAssertEqual(row.key, "Open Dark Reader: Plus")
        XCTAssertEqual(row.command, first)
        XCTAssertNil(first.key)
    }

    func testPartOfANameIsOfferedButNeverTakesReturn() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())

        XCTAssertEqual(AddressCommand.matching("downloads", in: browser), .downloads)
        XCTAssertNil(AddressCommand.near("downloads", in: browser), "a whole name is the command itself")
        for typed in ["down", "dwn", "Downl", "downlaods", "dowloads"] {
            XCTAssertEqual(AddressCommand.near(typed, in: browser), .downloads, typed)
        }
        XCTAssertEqual(AddressCommand.near("priv", in: browser), .newPrivateTab)
        XCTAssertEqual(AddressCommand.near("setings", in: browser), .settings)
        XCTAssertNil(AddressCommand.near("do", in: browser), "two letters are any search")
        XCTAssertNil(AddressCommand.near("weather", in: browser))

        let exact = browser.placeOffers(for: "downloads").offers
        XCTAssertEqual(exact.first?.command, .downloads, "a whole name still runs on Return")

        let part = browser.placeOffers(for: "dwn").offers
        XCTAssertEqual(part.last?.command, .downloads, "part of a name is offered, last")
        XCTAssertFalse(part.first?.kind.isCommand ?? true, "and Return still searches")
    }

    func testMenuCommandsAndSettingsPagesAreOfferedUnderTheRest() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.splitView, prefs.ai)
        defer { (prefs.splitView, prefs.ai) = saved }

        // By the words of the name, in any order, from their start.
        XCTAssertEqual(AddressCommand.listed("hide el", in: browser).first, .menu("view.hide"))
        XCTAssertEqual(AddressCommand.listed("page fin", in: browser).first, .menu("edit.find"))
        XCTAssertEqual(AddressCommand.listed("priv tab", in: browser).first, .menu("file.newPrivateTab"))
        XCTAssertEqual(AddressCommand.listed("appear", in: browser).first, .page(.appearance))
        XCTAssertEqual(AddressCommand.listed("privacy", in: browser).first, .page(.privacy))
        XCTAssertTrue(AddressCommand.listed("zoom", in: browser).starts(with: [.menu("view.zoomIn"), .menu("view.zoomOut")]))
        XCTAssertEqual(AddressCommand.menu("view.hide").title, "Hide Elements…")
        XCTAssertEqual(AddressCommand.menu("view.hide").key, ShortcutStore.shared.key(for: "view.hide")?.display)
        XCTAssertEqual(AddressCommand.page(.privacy).title, "Privacy Settings")

        // Never an address, nor two letters, nor what a word above already is.
        XCTAssertTrue(AddressCommand.listed("reload.com", in: browser).isEmpty)
        XCTAssertTrue(AddressCommand.listed("zo", in: browser).isEmpty)
        XCTAssertFalse(AddressCommand.listed("downloads", in: browser).contains(.menu("history.downloads")))
        XCTAssertFalse(AddressCommand.listed("address", in: browser).contains(.menu("file.openAddress")), "the field is open")

        // Hidden where the menu hides it: a feature off, no page, no pair.
        prefs.splitView = false
        XCTAssertFalse(AddressCommand.listed("split", in: browser).contains(.menu("tabs.split")))
        prefs.splitView = true
        XCTAssertTrue(AddressCommand.listed("split", in: browser).contains(.menu("tabs.split")))
        XCTAssertFalse(AddressCommand.listed("swap pages", in: browser).contains(.menu("tabs.swapSplit")), "no pair on screen")
        prefs.ai = false
        XCTAssertTrue(AddressCommand.listed("summarize", in: browser).isEmpty)
        let captures = prefs.capturesPages
        prefs.capturesPages = false
        XCTAssertFalse(AddressCommand.listed("capture", in: browser).contains(.menu("view.capture")), "Capture pages off")
        prefs.capturesPages = true
        XCTAssertTrue(AddressCommand.listed("capture", in: browser).contains(.menu("view.capture")))
        prefs.capturesPages = captures
        XCTAssertNotEqual(browser.active?.isWeb, true)
        XCTAssertTrue(AddressCommand.listed("reader", in: browser).isEmpty, "no page to read")

        // Under the search, so Return still searches; the menu's action runs.
        let offers = browser.placeOffers(for: "find on page").offers
        XCTAssertFalse(offers.first?.kind.isCommand ?? true)
        XCTAssertEqual(offers.last?.command, .menu("edit.find"))
        // Find needs a page; Hide Sidebar does not.
        let folded = browser.folded
        AddressCommand.menu("view.fold").run(on: browser)
        XCTAssertNotEqual(browser.folded, folded, "the menu's own action")
        AddressCommand.menu("view.fold").run(on: browser)
    }

    /// A suggestion carries a command by an identifier of its own
    /// (Suggestion.Command, in EdenCore): every command comes back as itself.
    func testEveryCommandSurvivesASuggestion() {
        let commands = AddressCommand.allCases + [.menu("tabs.pinRow"), .menu("view.fold")]
            + SettingsPanel.Page.allCases.map(AddressCommand.page)
        for command in commands {
            XCTAssertEqual(AddressCommand(command.suggested), command, "\(command)")
            XCTAssertEqual(Suggestion.command(command).command, command, "\(command)")
        }
        XCTAssertNil(AddressCommand(Suggestion.Command("page:nowhere")))
        XCTAssertNil(AddressCommand(Suggestion.Command("unknown")))
        let visited = Suggestion(key: "example.com", title: "", url: URL(string: "https://example.com")!, kind: .visited)
        XCTAssertNil(visited.command)
    }
}
