import AppKit
import XCTest
@testable import Eden

@MainActor
final class ReloadSelectedTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "reload-selected-\(getpid())", 1)
        super.setUp()
    }

    private func withBrowser(_ body: (Browser, [Tab]) throws -> Void) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browser.closeAll()
        let saved = (browser.prefs.usesTabGroups, browser.prefs.newTabPlace)
        defer {
            browser.closeAll()
            (browser.prefs.usesTabGroups, browser.prefs.newTabPlace) = saved
        }
        browser.prefs.usesTabGroups = false
        browser.prefs.newTabPlace = .next
        for number in 1...4 {
            browser.newTab()
            let url = try XCTUnwrap(URL(string: "about:blank#\(number)"))
            browser.tabs.last?.restore(url: url, title: "Tab \(number)")
        }
        try body(browser, browser.tabs)
    }

    func testNothingPickedIsTheTabInFront() throws {
        try withBrowser { browser, tabs in
            browser.select(tabs[1])
            XCTAssertEqual(browser.reloadTargets().map(\.id), [tabs[1].id])
        }
    }

    func testARangePickedIsReloadedWhole() throws {
        try withBrowser { browser, tabs in
            browser.select(tabs[1])
            browser.extendTabSelection(to: tabs[3], modifiers: .shift)
            let picked = [tabs[1].id, tabs[2].id, tabs[3].id]
            XCTAssertEqual(browser.reloadTargets().map(\.id), picked)
            XCTAssertEqual(browser.reloadTargets(fromOrigin: true).map(\.id), [tabs[1].id])
            try XCTUnwrap(Command.named("view.reload")).run(browser)
            XCTAssertEqual(browser.activeID, tabs[1].id)
            XCTAssertEqual(browser.selectedTabIDs, Set(picked))
            XCTAssertTrue(tabs.suffix(3).allSatisfy { $0.built != nil })
        }
    }

    func testOnlyWhatIsPickedEvenWithoutTheTabInFront() throws {
        try withBrowser { browser, tabs in
            browser.select(tabs[0])
            browser.extendTabSelection(to: tabs[2], modifiers: .command)
            browser.extendTabSelection(to: tabs[3], modifiers: .command)
            browser.extendTabSelection(to: tabs[0], modifiers: .command)
            XCTAssertEqual(browser.reloadTargets().map(\.id), [tabs[2].id, tabs[3].id])
        }
    }
}
