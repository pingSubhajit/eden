import XCTest

/// Eden for iPhone and iPad, driven as a person would: typing in the address
/// field, the tabs, a private tab, the page menu, pins, history and
/// settings. Each test starts with a fresh test store (EDEN_PROBE,
/// EDEN_FRESH), so nothing of anyone's browsing is read or written. Pages come
/// from UITests/Fixtures, which scripts/test.sh serves from the Mac, and a
/// step waits for a page's own words before going on — the address field
/// says where a tab is going before the page has arrived.
final class EdenUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment = ["EDEN_PROBE": "ui-tests", "EDEN_FRESH": "1"]
    }

    // MARK: - helpers

    /// Any element with `identifier`, whatever kind SwiftUI made of it: a
    /// list's row and a menu's item are cells, other controls buttons.
    private func all(_ identifier: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: identifier)
    }

    /// The menu item, or anything else, labelled `label`.
    private func labelled(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"

    /// Anything on screen whose label has `words` in it.
    private func saying(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// Types into the address field, over the address it starts with, and
    /// presses Go.
    private func go(_ text: String) {
        let field = app.textFields["address-field"]
        // A new tab on iPhone raises the field by itself: callers that open
        // one wait for the field first (newTab).
        if !field.exists { app.buttons["address"].tap() }
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        // The field starts with the address in it: cleared with its own
        // button, as a person would, rather than typed after.
        let clear = app.buttons["Clear"]
        if clear.waitForExistence(timeout: 1) { clear.tap() }
        field.typeText(text + "\n")
    }

    /// The address of a page served for the tests (UITests/Fixtures); the
    /// test is skipped when nothing serves them.
    private func fixture(_ name: String) throws -> String {
        guard let base = ProcessInfo.processInfo.environment["EDEN_FIXTURES"] else {
            throw XCTSkip("Run through apps/ios/scripts/test.sh, which serves the pages the tests load")
        }
        return base + "/" + name
    }

    /// The page's own words are on screen: it arrived.
    private func expectPage(_ words: String, timeout: TimeInterval = 20) {
        allowLocalNetwork()
        XCTAssertTrue(app.webViews.staticTexts[words].waitForExistence(timeout: timeout), "\(words) on the page")
    }

    /// On a real device the pages come over the local network
    /// (scripts/test-device.sh), which Eden asks once to reach.
    private func allowLocalNetwork() {
        #if !targetEnvironment(simulator)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 2) { allow.tap() }
        #endif
    }

    /// A served page, opened from the address field, and there.
    private func open(_ page: String, showing words: String) throws {
        go(try fixture(page))
        expectPage(words)
    }

    /// The address field at rest says `label`.
    private func expectAddress(_ label: String, timeout: TimeInterval = 20) {
        let pill = app.buttons["address"]
        let shown = NSPredicate(format: "label CONTAINS %@", label)
        expectation(for: shown, evaluatedWith: pill)
        waitForExpectations(timeout: timeout)
    }

    private func expectEnabled(_ element: XCUIElement, timeout: TimeInterval = 10) {
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    /// The page menu, open: on iPhone held up out of the pill, on iPad the
    /// More menu beside the address.
    private func showMenu() {
        if overview {
            let pill = app.buttons["address"]
            XCTAssertTrue(pill.waitForExistence(timeout: 5))
            pill.press(forDuration: 0.6)
            XCTAssertTrue(all("page-menu").firstMatch.waitForExistence(timeout: 5), "the page menu is up")
            XCTAssertFalse(app.textFields["address-field"].exists, "the hold didn't also start typing")
        } else {
            let menu = app.buttons["menu"].firstMatch
            XCTAssertTrue(menu.waitForExistence(timeout: 5))
            menu.tap()
        }
    }

    private func openMenu(_ item: String) {
        showMenu()
        if item == "Pin Tab" && overview {
            let entry = all("pin-tab").firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 5), "\(item) in the menu")
            entry.tap()
        } else {
            tapShown(item)
        }
    }

    /// Taps what is labelled `label` once it is on screen and can take it.
    /// The first match may be neither: a menu still opening, or the button
    /// of the same name that gives the keyboard its shortcut (BrowserKeys).
    private func tapShown(_ label: String) {
        let entries = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label))
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if let entry = entries.allElementsBoundByIndex.first(where: { $0.isHittable }) {
                entry.tap()
                return
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTFail("\(label) never became tappable")
    }

    /// The pin's own menu, from the page menu.
    private func openPinMenu() {
        showMenu()
        tapPinItem("pin-menu", "Pinned")
    }

    /// An item of the pin's menu, or the menu itself: by its identifier in
    /// the iPhone's own, and by its name in the iPad's, which is the
    /// system's and doesn't pass identifiers on.
    private func tapPinItem(_ identifier: String, _ label: String) {
        guard UIDevice.current.userInterfaceIdiom != .pad else { return tapShown(label) }
        let entry = all(identifier).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "\(label) in the pin's menu")
        entry.tap()
    }

    /// A new private tab, from holding Tabs on iPhone or New Tab on iPad.
    private func newPrivateTab() {
        let button = app.buttons[overview ? "tabs" : "new-tab"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.press(forDuration: 1)
        tapShown("New Private Tab")
    }

    /// Whether the tabs are in the overview, as on iPhone, rather than the
    /// sidebar: the app goes by the window's width, and so do the tests.
    private var overview: Bool {
        app.buttons["tabs"].exists
    }

    /// A new tab in front, from the tab overview or the sidebar.
    private func newTab() {
        if overview {
            app.buttons["tabs"].tap()
            XCTAssertTrue(app.buttons["new-tab"].waitForExistence(timeout: 5))
        }
        app.buttons["new-tab"].firstMatch.tap()
        // The field comes up with it, to be typed in.
        XCTAssertTrue(app.textFields["address-field"].waitForExistence(timeout: 5))
    }

    /// ⌘W, pressed until the tab is seen to have closed. The system keeps
    /// ⌘W for itself until the app in front has claimed it, which Eden does
    /// once a keyboard has been there for a moment, and XCTest's is there
    /// only while it presses a key: the first presses may do nothing at all.
    /// That is mostly one or two, but it has been five, so ten are allowed.
    private func closeFromKeyboard(until closed: () -> Bool) {
        for _ in 0..<10 {
            app.typeKey("w", modifierFlags: .command)
            if closed() { return }
        }
        XCTFail("⌘W closed nothing")
    }

    /// The tab at `index` in front: from the sidebar on iPad, and on iPhone
    /// from the deck, where the tabs keep their order and the one in front
    /// is at the front: another is behind it or ahead of it, and a sliver
    /// of it shows either way, near its left edge, to tap.
    private func switchToTab(_ index: Int) {
        if !overview {
            let row = all("tab-row").element(boundBy: index)
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
        } else {
            app.buttons["tabs"].tap()
            XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5))
            let card = all("tab-card").element(boundBy: index)
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            card.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.6)).tap()
        }
    }

    /// The card `behind` cards back from the front of the iPhone's deck,
    /// swiped to the front.
    private func frontCard(behind: Int) -> XCUIElement {
        let cards = all("tab-card")
        for _ in 0..<behind { app.swipeRight() }
        let card = cards.element(boundBy: cards.count - 1 - behind)
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        return card
    }

    /// The thing showing `words` hidden by touch: picked, offered, hidden.
    private func hideByTouch(_ words: String) {
        openMenu("Hide Elements…")
        XCTAssertTrue(all("hiding-bar").firstMatch.waitForExistence(timeout: 5))
        app.webViews.staticTexts[words].tap()
        XCTAssertTrue(all("hiding-offer").firstMatch.waitForExistence(timeout: 5), "the tap offers it")
        app.buttons["hide-confirm"].tap()
        expectGone(words)
        app.buttons["hide-done"].tap()
    }

    /// Everything hidden on the site in front, restored from its sheet.
    private func restoreAllHere() {
        openMenu("Hidden on This Site")
        let all = app.buttons["restore-all"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.tap()
        app.buttons["Done"].firstMatch.tap()
    }

    private func expectGone(_ words: String, timeout: TimeInterval = 5) {
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.webViews.staticTexts[words])
        waitForExpectations(timeout: timeout)
    }

    /// A switch in Settings turned on.
    private func turnOn(_ identifier: String) {
        openMenu("Settings")
        all("settings-spaces").firstMatch.tap()
        let toggle = app.switches[identifier]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        if toggle.value as? String != "1" {
            toggle.tap()
        }
        expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: toggle)
        waitForExpectations(timeout: 5)
        app.buttons["Done"].firstMatch.tap()
    }

    /// Where the space in front's pins and switcher are: the sidebar, or the
    /// tab overview, opened.
    private func showTabs() {
        guard overview else { return }
        app.buttons["tabs"].tap()
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5))
    }

    /// A sheet can still cover Done, and the address bar takes no taps
    /// until the page has grown back out of its card.
    private func hideTabs() {
        let done = app.buttons["tabs-done"]
        guard done.exists else { return }
        XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["address"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    /// The space in front's pins, wherever they are shown.
    private var pinTiles: XCUIElementQuery {
        let shown = app.buttons["tabs-done"].exists ? "tabs-pin-" : "sidebar-pin-"
        return app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", shown))
    }

    // MARK: - the tests

    private func seedTwoDevices() throws {
        let now = Date().timeIntervalSince1970
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(now),"seen":\(now - 120),"front":0,
          "tabs":[{"title":"The winter garden","url":"\(try fixture("garden.html"))"}]},
         {"device":"studio","name":"Studio","kind":"mac","at":\(now),"seen":\(now - 60),"front":0,
          "tabs":[{"title":"Page One","url":"\(try fixture("page-one.html"))"}],
          "closed":[{"title":"Page Two","url":"\(try fixture("page-two.html"))","at":\(now - 1)}]}]
        """
    }

    func testNewTabShowsOnePageWithBothDevices() throws {
        let url = try fixture("garden.html")
        let now = Date().timeIntervalSince1970
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"Studio","kind":"mac","at":\(now),
          "tabs":[{"title":"The winter garden","url":"\(url)"}]},
         {"device":"phone","name":"Phone","kind":"iphone","at":\(now),
          "tabs":[{"title":"Garden","url":"\(url)"}]}]
        """
        app.launch()
        newTab()
        app.textFields["address-field"].typeText("winter garden")
        let pages = app.buttons.matching(NSPredicate(format: "identifier == 'suggestion' AND label CONTAINS 'Studio'"))
        XCTAssertTrue(pages.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(pages.count, 1)
        XCTAssertTrue(pages.firstMatch.label.contains("Phone"))
        pages.firstMatch.tap()
        expectPage("The winter garden")
    }

    func testContinueFromTwoDevices() throws {
        try seedTwoDevices()
        app.launch()
        let cards = all("continue-elsewhere")
        let first = cards.element(boundBy: 0)
        let second = cards.element(boundBy: 1)
        XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertTrue(first.label.contains("Studio"))
        if !second.isHittable { first.swipeLeft() }
        XCTAssertTrue(second.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(second.label.contains("MacBook"))

        second.swipeLeft()
        let closed = all("last-closed").firstMatch
        XCTAssertTrue(closed.wait(for: \.isHittable, toEqual: true, timeout: 5))
        if !second.isHittable { closed.swipeRight() }
        XCTAssertTrue(second.wait(for: \.isHittable, toEqual: true, timeout: 5))
        second.tap()
        expectPage("The winter garden")
    }

    func testBackAndForwardFollowThePages() throws {
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        try open("page-two.html", showing: "PAGE-TWO")
        // WebKit says it can go back a moment after the page arrives.
        expectEnabled(app.buttons["back"])
        app.buttons["back"].tap()
        expectPage("PAGE-ONE")
        // On iPhone, forward is in the page menu, beside back again there.
        if overview {
            XCTAssertFalse(app.buttons["forward"].exists, "no forward in the bar")
            showMenu()
            let forward = app.buttons["menu-forward"]
            expectEnabled(forward)

            forward.tap()
        } else {
            expectEnabled(app.buttons["forward"])

            app.buttons["forward"].tap()
        }
        expectPage("PAGE-TWO")
    }

    /// iPhone's bar walks between tabs with a sideways swipe, the page
    /// following, and a swipe up brings up the tabs.
    func testTheBarWalksBetweenTabsAndLiftsThem() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad's tabs are in the sidebar")
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        // Before the first tab there is nowhere to go: the page gives, and
        // comes back.
        app.buttons["address"].swipeRight()
        expectPage("PAGE-ONE")
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        // A slow drag a little way springs back, the page live again.
        let pill = app.buttons["address"]
        pill.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: pill.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.2)
        expectPage("PAGE-TWO")
        // Back to the first, the one before, and straight on again.
        app.buttons["address"].swipeRight()
        expectPage("PAGE-ONE")
        app.buttons["address"].swipeLeft()
        expectPage("PAGE-TWO")
        // Past the last, a new tab, the field up to type in.
        app.buttons["address"].swipeLeft()
        XCTAssertTrue(app.textFields["address-field"].waitForExistence(timeout: 5), "the field up for the new tab")
        app.buttons["cancel"].tap()
        expectation(for: NSPredicate(format: "label == 'Search or enter address'"), evaluatedWith: app.buttons["address"])
        waitForExpectations(timeout: 5)
        // From an empty tab, no other one past it.
        app.buttons["address"].swipeLeft()
        sleep(1)
        // Held for the page menu, a finger moving on is the menu's: neither
        // the tabs nor a walk.
        let held = app.buttons["address"]
        held.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.6, thenDragTo: held.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -3)))
        XCTAssertTrue(all("page-menu").firstMatch.waitForExistence(timeout: 5), "the page menu stays")
        XCTAssertFalse(app.buttons["tabs-done"].exists, "no tabs from a hold")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: all("page-menu").firstMatch)
        waitForExpectations(timeout: 5)
        sleep(1)
        app.buttons["address"].swipeUp()
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5), "the tabs, lifted")
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: all("tab-card"))
        waitForExpectations(timeout: 5)
    }

    /// iPhone's tabs: the overview of cards. iPad has its sidebar instead.
    func testTabsOpenSwitchAndClose() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad shows its tabs in the sidebar")
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        XCTAssertEqual(app.buttons["tabs"].label, "Tabs")
        app.buttons["tabs"].tap()
        XCTAssertTrue(app.buttons["new-tab"].waitForExistence(timeout: 5))

        app.buttons["new-tab"].tap()
        // Only choosing a destination creates the second card.
        XCTAssertTrue(app.textFields["address-field"].waitForExistence(timeout: 5))
        app.buttons["cancel"].tap()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["address"].label, "Search or enter address")
        try open("page-two.html", showing: "PAGE-TWO")
        app.buttons["tabs"].tap()
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5))
        // Done is the browser's bar turning, a moment before the cards come.
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: all("tab-card"))
        waitForExpectations(timeout: 5)
        // Back to the first: it waits behind the new one, to the left.
        frontCard(behind: 1).tap()
        expectPage("PAGE-ONE")
        // Thrown up and away, it leaves the other.
        app.buttons["tabs"].tap()
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5))
        frontCard(behind: 0).swipeUp()
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: all("tab-card"))
        waitForExpectations(timeout: 5)
        app.buttons["tabs-done"].tap()
    }

    /// The deck's More menu: a page thrown away comes back from Recently
    /// Closed, Settings opens over the deck, and Close All Tabs asks first,
    /// then leaves the room empty.
    func testTheDecksMoreMenuReopensAndClosesAll() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad shows its tabs in the sidebar")
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        app.buttons["tabs"].tap()
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5))
        let cards = all("tab-card")
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: cards)
        waitForExpectations(timeout: 5)

        // Thrown away, then picked from Recently Closed.
        frontCard(behind: 1).swipeUp()
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: cards)
        waitForExpectations(timeout: 5)
        // The toast offering Reopen sits over the head until it goes.
        XCTAssertTrue(app.buttons["reopen-tab"].waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["reopen-tab"])
        waitForExpectations(timeout: 15)
        let more = app.buttons["tabs-more"]
        more.tap()
        let recent = labelled("Recently Closed")
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        recent.tap()
        let page = labelled("Page One")
        XCTAssertTrue(page.waitForExistence(timeout: 5), "the page thrown away is offered back")

        page.tap()
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: cards)
        waitForExpectations(timeout: 5)

        // Settings, over the deck.
        more.tap()
        let settings = all("tabs-settings").firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let sheet = app.navigationBars["Settings"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        sheet.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5))

        // Close All asks first, then the room's tabs go.
        more.tap()
        let closeAll = all("close-all-tabs").firstMatch
        XCTAssertTrue(closeAll.waitForExistence(timeout: 5))
        closeAll.tap()
        let confirm = app.buttons["close-all-confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "closing every tab asks first")

        confirm.tap()
        // New Tab is visible, but the room has no cards.
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
        expectAddress("Search or enter address")
        app.buttons["tabs"].tap()
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["empty-new-tab"].waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "count == 0"), evaluatedWith: cards)
        waitForExpectations(timeout: 5)
    }

    // MARK: the iPad's column

    private func skipUnlessPad() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "The iPad's column")
    }

    func testPadDeviceActionsAndSelection() throws {
        try skipUnlessPad()
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"Office","kind":"mac","at":\(Date().timeIntervalSince1970),"front":0,"tabs":[
          {"title":"First","url":"https://one.example/"},
          {"title":"Second","url":"https://two.example/"},
          {"title":"Third","url":"https://three.example/"},
          {"title":"Work only","url":"https://four.example/"}]}]
        """
        app.launch()
        let device = all("sidebar-device").firstMatch
        XCTAssertTrue(device.waitForExistence(timeout: 8))
        device.tap()
        XCTAssertEqual(device.value as? String, "Open, 3 tabs")
        let remote = all("other-tab")
        XCTAssertTrue(remote.firstMatch.waitForExistence(timeout: 5))
        remote.firstMatch.press(forDuration: 1)
        XCTAssertTrue(labelled("Share").waitForExistence(timeout: 5))
        tapShown("Close Tab on Office")
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: remote)
        waitForExpectations(timeout: 5)
        device.press(forDuration: 1)
        XCTAssertTrue(labelled("Copy All Links").waitForExistence(timeout: 5))
        tapShown("Open All Here")
        let rows = all("tab-row")
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: rows)
        waitForExpectations(timeout: 5)
        rows.firstMatch.press(forDuration: 1)
        XCTAssertTrue(labelled("Close Tabs Below").waitForExistence(timeout: 5))
        tapShown("Select Tabs")
        rows.element(boundBy: 1).tap()
        app.buttons["selected-tab-actions"].tap()
        tapShown("Close Selected Tabs")
        XCTAssertTrue(rows.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertEqual(remote.count, 2)
    }

    /// Its tabs: a new one is typed over the page in front, and has its row
    /// once there is a page in it; given up, there is none.
    func testThePadShowsItsTabsInTheSidebar() throws {
        try skipUnlessPad()
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        let rows = all("tab-row")
        XCTAssertEqual(rows.count, 1)
        newTab()
        XCTAssertTrue(app.webViews.staticTexts["PAGE-ONE"].exists, "the page still there behind the field")
        XCTAssertEqual(rows.count, 1, "no row for a tab with nowhere to be")
        app.buttons["cancel"].coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
        XCTAssertTrue(app.textFields["address-field"].waitForNonExistence(timeout: 5))
        expectAddress("localhost", timeout: 5)
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        XCTAssertEqual(rows.count, 2)

        rows.element(boundBy: 0).tap()
        expectPage("PAGE-ONE")
        // Clear, under what is kept, takes the open tabs and offers them
        // back.
        XCTAssertFalse(app.buttons["sidebar-clear"].exists, "nothing kept, so no line")
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(pinTiles.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(rows.count, 1)
        app.buttons["sidebar-clear"].tap()
        XCTAssertTrue(rows.firstMatch.waitForNonExistence(timeout: 5))
        expectPage("PAGE-ONE")
        app.buttons["reopen-tab"].tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
    }

    /// Put away with its button or ⌘S, the column leaves the page the whole
    /// window and a pill in its place, which folds as the page is read.
    func testThePadsColumnHidesAndComesBack() throws {
        try skipUnlessPad()
        app.launch()
        try open("tall.html", showing: "TOP-TEXT")
        app.buttons["hide-column"].tap()
        let show = app.buttons["show-column"]
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["hide-column"].wait(for: \.isHittable, toEqual: false, timeout: 5))
        XCTAssertEqual(app.webViews.firstMatch.frame.width, app.frame.width, accuracy: 1, "the page has the whole window")

        app.webViews.firstMatch.swipeUp()
        let tucked = app.buttons["address-tucked"]
        XCTAssertTrue(tucked.waitForExistence(timeout: 5), "the pill folds to the name")
        XCTAssertFalse(show.exists, "and its buttons go")
        XCTAssertFalse(app.buttons["bar-new-tab"].exists)

        tucked.tap()
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        // Typed in from there, over the page.
        // The column's own address is still there, out of sight.
        let address = try XCTUnwrap(all("address").allElementsBoundByIndex.first { $0.isHittable }, "the pill's address")
        address.tap()
        XCTAssertTrue(app.textFields["address-field"].waitForExistence(timeout: 5))
        // Which the system takes for Escape: XCTest sends no .escape here.
        app.typeKey(".", modifierFlags: .command)
        XCTAssertTrue(app.textFields["address-field"].waitForNonExistence(timeout: 5), "Escape puts it away")
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(app.buttons["hide-column"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(show.waitForNonExistence(timeout: 5))
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(show.waitForExistence(timeout: 5))
    }


    /// A tab carried up to the head of the column is pinned as a square, and
    /// let go of under the line, a tab again.
    func testDraggingInThePadsColumnPinsAndUnpins() throws {
        try skipUnlessPad()
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        let rows = all("tab-row")
        XCTAssertEqual(rows.count, 2)
        let address = app.buttons["address"]
        let head = address.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 1)).withOffset(CGVector(dx: 0, dy: 34))
        // The touches keep to their times however far behind a busy Mac
        // leaves the app: it can stop for seconds as the row lifts. Held
        // until the row's menu is open, which moving on takes the row from,
        // and over its place until the app has caught up.
        rows.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            .press(forDuration: 4, thenDragTo: head, withVelocity: .slow, thenHoldForDuration: 3)
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: pinTiles)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(pinTiles.firstMatch.frame.height, 50, accuracy: 1, "a square, not a row")

        expectPage("PAGE-TWO")
        // Picked up again straight after it was put down.
        let last = rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 1.4))
        pinTiles.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 4, thenDragTo: last, withVelocity: .slow, thenHoldForDuration: 3)
        expectation(for: NSPredicate(format: "count == 0"), evaluatedWith: pinTiles)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(rows.count, 2)
        expectPage("PAGE-TWO")
    }

    @MainActor
    func testPrivateTabsNeverAskForASiteIcon() async throws {
        let fixture = try fixture("icon-check")
        try XCTSkipUnless(URL(string: fixture)?.host == "localhost", "Uses the simulator's loopback address")
        app.launch()
        let address = fixture.replacingOccurrences(of: "localhost", with: "127.0.0.1")
        let status = try XCTUnwrap(URL(string: address)?.deletingLastPathComponent().appendingPathComponent("icon-requested"))

        newPrivateTab()
        go(address)
        expectPage("PAGE-ONE")
        showTabs()
        hideTabs()
        showMenu()
        let (privateResult, _) = try await URLSession.shared.data(from: status)
        XCTAssertEqual(String(decoding: privateResult, as: UTF8.self), "no")

        // The same site must still receive an icon request in an ordinary tab.
        app.terminate()
        app.launch()
        go(address)
        expectPage("PAGE-ONE")
        let (ordinaryResult, _) = try await URLSession.shared.data(from: status)
        XCTAssertEqual(String(decoding: ordinaryResult, as: UTF8.self), "yes")
    }

    func testAPrivateTabSaysWhatItKeeps() throws {
        app.launch()
        newPrivateTab()
        XCTAssertTrue(all("private-note").firstMatch.waitForExistence(timeout: 5))

        try open("page-one.html", showing: "PAGE-ONE")
        // It isn't in history.
        openMenu("History")
        XCTAssertTrue(all("history-title").firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(all("history-row").count, 0)
    }

    /// A file the page can't show is downloaded, said, and listed in
    /// Downloads; a private tab's is listed apart, and goes with its tab.
    func testAFileIsDownloadedAndAPrivateOneGoesWithItsTab() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad closes its tabs from the sidebar")
        app.launch()
        try open("download.html", showing: "DOWNLOAD-PAGE")
        app.webViews.links["Get the notes"].tap()
        XCTAssertTrue(app.staticTexts["Downloaded notes.zip"].waitForExistence(timeout: 10), "the download is said")

        // The page it came from stays.
        expectPage("DOWNLOAD-PAGE")
        openMenu("Downloads")
        XCTAssertTrue(app.navigationBars["Downloads"].waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: all("download-row"))
        waitForExpectations(timeout: 5)

        app.buttons["Done"].firstMatch.tap()

        newPrivateTab()
        try open("download.html", showing: "DOWNLOAD-PAGE")
        app.webViews.links["Get in new window"].tap()
        XCTAssertTrue(app.staticTexts["Downloaded notes.zip"].waitForExistence(timeout: 10))
        openMenu("Downloads")
        XCTAssertTrue(app.staticTexts["Private"].waitForExistence(timeout: 5), "listed apart")
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: all("download-row"))
        waitForExpectations(timeout: 5)
        app.buttons["Done"].firstMatch.tap()

        // The private tab closed: its file is gone, the other kept.
        showMenu()
        let close = app.alerts["page-menu"].buttons["close-tab"]
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 5))
        close.tap()
        openMenu("Downloads")
        XCTAssertTrue(app.navigationBars["Downloads"].waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: all("download-row"))
        waitForExpectations(timeout: 5)
        XCTAssertFalse(app.staticTexts["Private"].exists)
        // Swiped away, it is deleted.
        all("download-row").firstMatch.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No Downloads"].waitForExistence(timeout: 5))
    }

    /// A page that doesn't arrive says why, plainly, with the address it was
    /// going to; Try Again goes there again, not to the page before.
    func testPrivatePreviewDoesNotSaveAFile() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "Uses the phone menu")
        app.launch()
        newPrivateTab()
        try open("download.html", showing: "DOWNLOAD-PAGE")
        app.webViews.links["Get the notes"].press(forDuration: 1)
        XCTAssertTrue(app.staticTexts["Open the link to download this file."].waitForExistence(timeout: 8))
        XCTAssertFalse(all("preview-private").firstMatch.exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.85)).tap()
        expectGoneElement(all("preview-open").firstMatch)
        openMenu("Downloads")
        XCTAssertTrue(app.navigationBars["Downloads"].waitForExistence(timeout: 5))
        XCTAssertEqual(all("download-row").count, 0)
    }

    private func expectGoneElement(_ element: XCUIElement, timeout: TimeInterval = 5) {
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    func testAThingHiddenByTouchStaysHiddenUntilRestored() throws {
        app.launch()
        try open("hide.html", showing: "BANNER-TEXT")
        openMenu("Hide Elements…")
        XCTAssertTrue(app.descendants(matching: .any)["hiding-bar"].waitForExistence(timeout: 5))
        app.webViews.staticTexts["BANNER-TEXT"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["hiding-offer"].waitForExistence(timeout: 5), "the tap offers it")

        app.buttons["hide-confirm"].tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.webViews.staticTexts["BANNER-TEXT"])
        waitForExpectations(timeout: 5)
        app.buttons["hide-done"].tap()
        // Opened again, it is still hidden.
        try open("hide.html", showing: "CONTENT-TEXT")
        XCTAssertFalse(app.webViews.staticTexts["BANNER-TEXT"].exists)
        openMenu("Hidden on This Site")
        let row = all("hidden-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        labelled("Restore").tap()
        app.buttons["Done"].firstMatch.tap()
        expectPage("BANNER-TEXT")
    }

    /// A change in one tab reaches the others: a page open there at once, and
    /// one coming back with Back — which WebKit may bring back from its
    /// cache as it was, scripts and all.
    func testWhatIsHiddenOrRestoredReachesEveryTabOnTheSite() throws {
        app.launch()
        try open("hide.html", showing: "BANNER-TEXT")
        hideByTouch("BANNER-TEXT")
        newTab()
        try open("hide.html", showing: "CONTENT-TEXT")
        XCTAssertFalse(app.webViews.staticTexts["BANNER-TEXT"].exists, "hidden in a new tab")
        restoreAllHere()
        expectPage("BANNER-TEXT", timeout: 5)

        // The first tab, still on the page: restored there too.
        switchToTab(0)
        expectPage("BANNER-TEXT", timeout: 5)

        // Hidden again there, and left for another page.
        hideByTouch("BANNER-TEXT")
        try open("page-one.html", showing: "PAGE-ONE")
        switchToTab(1)
        expectGone("BANNER-TEXT")
        restoreAllHere()
        expectPage("BANNER-TEXT", timeout: 5)

        // Back in the first tab, the page — from WebKit's cache, as it was
        // left, scripts and all — as what is hidden says now.
        switchToTab(0)
        expectEnabled(app.buttons["back"])
        app.buttons["back"].tap()
        expectPage("CONTENT-TEXT")
        expectPage("FROM-CACHE", timeout: 5)
        expectPage("BANNER-TEXT", timeout: 5)
    }

    private func manageSpaces() {
        let chip = app.buttons["space-switcher"]
        if app.buttons["tabs-done"].exists {
            chip.press(forDuration: 1)
            labelled("Manage Spaces…").tap()
        } else {
            chip.tap()
        }
    }

    private func makeWorkSpace() {
        showTabs()
        manageSpaces()

        app.buttons["space-new"].tap()
        let name = app.textFields["space-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Work\n")
        app.buttons["Green"].tap()

        app.buttons["space-save"].tap()
        XCTAssertTrue(app.buttons["space-switcher"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["space-switcher"].label, "Space: Work")

        hideTabs()
    }

    func testSpaceKeepsFetchSignInAfterBackgrounding() throws {
        app.launch()
        turnOn("uses-spaces")
        makeWorkSpace()
        try open("session.html", showing: "Signed out")
        app.webViews.buttons["Sign in here"].tap()
        expectPage("Signed in")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.terminate()
        app.launchEnvironment["EDEN_FRESH"] = nil
        app.launch()
        expectPage("Signed in")
    }

    func testSwitchProfilesFromTabs() throws {
        app.launch()
        turnOn("uses-spaces")
        openMenu("Settings")
        all("settings-spaces").firstMatch.tap()
        all("setting-profiles").firstMatch.tap()
        all("profile-new").firstMatch.tap()
        let field = app.textFields["profile-name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Studio")
        app.buttons["profile-save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        showTabs()
        let current = app.buttons["space-switcher"]
        XCTAssertTrue(current.wait(for: \.label, toEqual: "Space: Studio", timeout: 5))
        XCTAssertFalse(all("profile-switcher").firstMatch.exists)
        if UIDevice.current.userInterfaceIdiom == .phone {
            defer { XCUIDevice.shared.orientation = .portrait }
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(current.wait(for: \.isHittable, toEqual: true, timeout: 5))

        }
        XCTAssertTrue(current.wait(for: \.isHittable, toEqual: true, timeout: 5))
        current.tap()
        let personal = app.buttons["space-option-00000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(personal.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(personal.label, "Personal")

        personal.tap()
        showTabs()
        XCTAssertTrue(current.wait(for: \.label, toEqual: "Space: Personal", timeout: 5))
        current.tap()
        app.buttons["space-new"].tap()
        let name = app.textFields["space-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Research\n")
        let picker = app.buttons["space-profile"]
        XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 5))
        picker.tap()
        tapShown("Studio")
        XCTAssertEqual(picker.value as? String, "Studio")

        app.buttons["space-save"].tap()
        showTabs()
        XCTAssertTrue(current.wait(for: \.label, toEqual: "Space: Research", timeout: 5))
        current.tap()
        let research = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'space-option-' AND label BEGINSWITH 'Research'")).firstMatch
        XCTAssertTrue(research.waitForExistence(timeout: 5))
        XCTAssertFalse(research.label.contains("Studio"))
        XCTAssertTrue(research.isSelected)

        app.buttons["Edit"].firstMatch.tap()
        research.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Research")
        XCTAssertTrue(all("space-attached-profile").firstMatch.waitForExistence(timeout: 5))

        if UIDevice.current.userInterfaceIdiom == .pad {
            app.buttons["panel-close"].tap()
            XCTAssertTrue(current.wait(for: \.isHittable, toEqual: true, timeout: 5))
            app.typeKey("1", modifierFlags: .control)
            XCTAssertTrue(current.wait(for: \.label, toEqual: "Space: Personal", timeout: 5))
            let row = app.buttons["new-tab"].firstMatch
            let from = row.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -190, dy: 0)))
            XCTAssertTrue(current.wait(for: \.label, toEqual: "Space: Studio", timeout: 5))
        }
    }

    /// Spaces turned on, one made, each with its own tabs, and deleted.
    func testEachSpaceKeepsItsOwnTabs() throws {
        app.launch()
        turnOn("uses-spaces")
        try open("page-one.html", showing: "PAGE-ONE")
        makeWorkSpace()
        try open("page-two.html", showing: "PAGE-TWO")

        // Back in Personal: its tab, as it was left.
        showTabs()
        manageSpaces()
        app.buttons["space-option-00000000-0000-0000-0000-000000000001"].tap()
        hideTabs()
        expectPage("PAGE-ONE")

        // Work deleted, with its tab.
        showTabs()
        manageSpaces()
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'space-option-'"))
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: rows)
        waitForExpectations(timeout: 5)
        let work = rows.element(boundBy: 1)
        // XCTest reports an empty visible frame for a swipe on a button
        // inside a popover. Drag across the same row using its screen frame.
        let frame = work.frame
        XCTAssertFalse(frame.isEmpty)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: frame.midX + frame.width * 0.35, dy: frame.midY))
        let end = origin.withOffset(CGVector(dx: frame.midX - frame.width * 0.25, dy: frame.midY))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        labelled("Delete").tap()
        let confirm = app.buttons["space-delete-confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: rows)
        waitForExpectations(timeout: 5)
        if app.buttons["panel-close"].exists { app.buttons["panel-close"].tap() }
        else { rows.firstMatch.tap() }
        XCTAssertTrue(app.buttons["space-new"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons["space-switcher"].label, "Space: Personal")
        hideTabs()
        expectPage("PAGE-ONE")
    }

    /// A page pinned, taken elsewhere and brought home, and unpinned.
    func testAPinGoesHomeAndUnpinsKeepingThePage() throws {
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        openMenu("Pin Tab")
        showTabs()
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: pinTiles)
        waitForExpectations(timeout: 5)

        hideTabs()
        try open("page-two.html", showing: "PAGE-TWO")
        openPinMenu()
        let home = labelled("Back to Pinned Page")
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        home.tap()
        expectPage("PAGE-ONE")
        // Closed, it rests: still a pin, its page let go.
        openPinMenu()
        tapPinItem("pin-close", "Close Tab")
        showTabs()
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: pinTiles)
        waitForExpectations(timeout: 5)
        pinTiles.firstMatch.tap()
        if overview { XCTAssertTrue(app.buttons["tabs-done"].waitForNonExistence(timeout: 5)) }
        expectPage("PAGE-ONE")
        openPinMenu()
        let unpin = labelled("Unpin")
        XCTAssertTrue(unpin.waitForExistence(timeout: 5))
        unpin.tap()
        expectPage("PAGE-ONE")
        showTabs()
        XCTAssertEqual(pinTiles.count, 0)
        hideTabs()
    }

    private func openHistorySearch() -> XCUIElement {
        let field: XCUIElement
        if device == "iPhone" {
            field = app.textFields["history-search"]
        } else {
            // In a narrow iPad window, the device picker leaves room for
            // a Search button. The sidebar has its own Search button.
            field = app.searchFields["Search History"].firstMatch
            let button = app.navigationBars.buttons["Search"].firstMatch
            if !field.exists && button.waitForExistence(timeout: 2) { button.tap() }
        }
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        return field
    }

    func testHistoryClearingSearchDropsHiddenSelections() throws {
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        openMenu("History")
        let row = all("history-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        all("history-day").firstMatch.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        let sidebar = app.buttons["hide-column"]
        let sidebarOpen = device == "iPad" && sidebar.isHittable
        let search = openHistorySearch()
        search.tap()
        search.typeText("page-one\n")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let options = all("history-options").firstMatch
        XCTAssertTrue(options.wait(for: \.isHittable, toEqual: true, timeout: 5))
        if sidebarOpen { XCTAssertTrue(sidebar.isHittable) }
        options.tap()
        tapShown("Select")
        row.tap()
        let remove = all("history-remove").firstMatch
        XCTAssertTrue(remove.isEnabled)
        search.tap()
        if device == "iPhone" { app.buttons["Clear"].tap() }
        else { search.buttons.firstMatch.tap() }
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        XCTAssertFalse(remove.isEnabled)
    }

    func testHistoryReturnsToSearch() throws {
        app.launchEnvironment["EDEN_STATIC_UI"] = "1"
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        try open("page-two.html", showing: "PAGE-TWO")
        openMenu("History")
        let search = openHistorySearch()
        search.tap()
        search.typeText("page-one\n")
        let row = all("history-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        expectPage("PAGE-ONE")
        all("back").firstMatch.tap()
        XCTAssertEqual(openHistorySearch().value as? String, "page-one")
        let start = ContinuousClock.now
        row.press(forDuration: 0.8)
        tapShown("Show surrounding pages")
        XCTAssertLessThan(start.duration(to: .now), .seconds(60), "XCTest waited for the menu animation")
        XCTAssertTrue(saying("Page Two").waitForExistence(timeout: 5))
    }

    func testHistoryKeepsPlacesAndForgetsThem() throws {
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        openMenu("History")
        let row = all("history-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))

        all("history-options").firstMatch.tap()
        tapShown("Clear History")
        tapShown("All history")
        let clear = labelled("Clear History")
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        XCTAssertTrue(labelled("No History").waitForExistence(timeout: 5))
    }

    func testSearchSuggestionsStartOnAndStayOffAfterRelaunch() throws {
        let endpoint = try fixture("suggest?q=%s")
        try XCTSkipUnless(URL(string: endpoint)?.host == "localhost", "The fake engine runs on the simulator host")
        app.launchEnvironment["EDEN_SUGGEST_TEST_URL"] = endpoint
        app.launch()

        func typeWords() {
            let field = app.textFields["address-field"]
            if !field.exists { app.buttons["address"].tap() }
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.typeText("fern")
        }

        typeWords()
        XCTAssertTrue(labelled("fern care").waitForExistence(timeout: 4))
        app.buttons["cancel"].tap()
        openMenu("Settings")
        all("settings-browsing").firstMatch.tap()
        let suggestions = app.switches["suggestions"]
        XCTAssertTrue(suggestions.waitForExistence(timeout: 4))
        XCTAssertEqual(suggestions.value as? String, "1")
        suggestions.tap()
        XCTAssertEqual(suggestions.value as? String, "0")
        app.terminate()
        app.launchEnvironment["EDEN_FRESH"] = nil
        app.launch()
        typeWords()
        XCTAssertTrue(all("suggestion").firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(labelled("fern care").waitForExistence(timeout: 2))
    }

    /// A page's own field at its foot raises the keyboard, and the page is
    /// told of it: the field ends up clear of the bar riding the keyboard.
    func testAPagesOwnFieldStaysClearOfTheBar() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "The iPhone's bar")
        app.launch()
        try open("form.html", showing: "FORM-TOP")
        let page = app.webViews.firstMatch
        let input = page.textFields["FORM-FIELD"]
        // To the page's end, where it stops clear of the bar.
        for _ in 0..<4 { page.swipeUp() }
        sleep(1)
        XCTAssertTrue(input.isHittable, "the page's field in sight")
        input.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        // The pill, open or folded.
        let pill = app.buttons["address"].exists ? app.buttons["address"] : app.buttons["address-tucked"]
        XCTAssertTrue(pill.exists)
        XCTAssertLessThanOrEqual(input.frame.maxY, pill.frame.minY + 1, "the field above the bar")
    }

    /// The blocker hides an ad slot on a page, and turned off in Settings,
    /// the slot shows again once the page reloads.
    func testTheBlockerHidesAdsUntilTurnedOff() throws {
        app.launch()
        // Served over http by scripts/test.sh: the blocker, WebKit's content
        // rules, doesn't apply to a data: page.
        go(try fixture("ad-slot.html"))
        let plain = app.webViews.staticTexts["PLAIN-WORDS"]
        XCTAssertTrue(plain.waitForExistence(timeout: 20), "the page arrived")
        XCTAssertFalse(app.webViews.staticTexts["ADVERT-WORDS"].exists, "the ad slot is hidden")


        openMenu("Settings")
        all("settings-privacy").firstMatch.tap()
        let blocks = app.switches["blocks"]
        XCTAssertTrue(blocks.waitForExistence(timeout: 5))
        blocks.switches.firstMatch.exists ? blocks.switches.firstMatch.tap() : blocks.tap()
        // The switch says so a moment later on a busy iPad.
        expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: blocks)
        waitForExpectations(timeout: 5)
        app.buttons["Done"].tap()
        app.buttons["reload"].tap()
        XCTAssertTrue(app.webViews.staticTexts["ADVERT-WORDS"].waitForExistence(timeout: 20), "the ad slot shows")
    }

    /// A page can't send itself to another app; a link tapped in it can,
    /// once you say so.
    func testAnotherAppOpensOnlyFromATappedLinkAndAfterAsking() throws {
        app.launch()
        go(try fixture("app-links.html"))
        XCTAssertTrue(app.webViews.staticTexts["APP-LINKS"].waitForExistence(timeout: 20))
        // The page's own redirect, a moment after it loads: no question.
        sleep(2)
        XCTAssertFalse(app.alerts.firstMatch.exists, "a page sending itself away asks nothing")
        app.webViews.links["TEXT-SOMEONE"].tap()
        let ask = app.alerts.firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "a tapped link asks first")
        XCTAssertTrue(ask.staticTexts["This page wants to open another app (sms)."].exists)

        ask.buttons["Cancel"].tap()
        XCTAssertTrue(app.webViews.staticTexts["APP-LINKS"].exists, "and Cancel stays on the page")
    }

    func testPhoneDeviceActions() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "Uses the phone deck")
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"Office","kind":"mac","at":\(Date().timeIntervalSince1970),"front":0,"tabs":[
          {"title":"First","url":"https://one.example/"},
          {"title":"Second","url":"https://two.example/"}]}]
        """
        app.launch()
        showTabs()
        app.buttons["other-devices"].tap()
        labelled("Office").tap()
        let menu = app.buttons["stack-menu"]
        XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 5))
        menu.tap()
        XCTAssertTrue(labelled("Copy All Links").waitForExistence(timeout: 5))
        tapShown("Open All Here")
        let local = all("tab-card")
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: local)
        waitForExpectations(timeout: 5)
        labelled("First").press(forDuration: 1)
        // A tall card leaves room for just the first few menu items.
        let below = labelled("Close Tabs Below")
        XCTAssertTrue(below.waitForExistence(timeout: 5))
        if !below.isHittable { labelled("Pin Tab").swipeUp() }
        tapShown("Close Tabs Below")
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: local)
        waitForExpectations(timeout: 5)
    }

    private func groupFrontCards() {
        let card = frontCard(behind: 0)
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.48))
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.55, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.5)
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Reading")
        let save = app.alerts.buttons["Save"]
        expectation(for: NSPredicate(format: "enabled == true AND hittable == true"), evaluatedWith: save)
        waitForExpectations(timeout: 5)
        save.tap()
    }

    func testGroupingCards() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "Uses the phone deck")
        app.launch()
        try open("coast.html", showing: "A day on the coast")
        newTab()
        try open("garden.html", showing: "The winter garden")
        showTabs()
        groupFrontCards()
        let group = all("deck-stack").firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        XCTAssertEqual(all("tab-card").count, 0)

        group.tap()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        XCTAssertEqual(all("tab-card").count, 2)

        // Fold from the other page. Opening again must resume at that page.
        let pages = all("tab-card")
        let first = pages.element(boundBy: 0)
        let second = pages.element(boundBy: 1)
        let center = app.frame.midX
        let atStart = abs(first.frame.midX - center) < abs(second.frame.midX - center)
        if atStart { first.swipeLeft() } else { second.swipeRight() }
        let selected = atStart ? second : first
        XCTAssertEqual(selected.frame.midX, center, accuracy: 8)
        selected.swipeDown()
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        XCTAssertEqual(pages.count, 0)
        group.tap()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        XCTAssertEqual(selected.frame.midX, center, accuracy: 8)
        // The persistent plus button creates a member of the open group.
        app.buttons["new-tab"].tap()
        try open("page-one.html", showing: "PAGE-ONE")
        showTabs()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        XCTAssertEqual(pages.count, 3)
        let added = labelled("Page One")
        XCTAssertTrue(added.wait(for: \.isHittable, toEqual: true, timeout: 5))

        added.swipeUp()
        let closed = pages.matching(NSPredicate(format: "value == 'Closed'")).firstMatch
        XCTAssertTrue(closed.waitForExistence(timeout: 5))
        XCTAssertEqual(pages.count, 3)
        closed.swipeUp()
        XCTAssertTrue(closed.waitForNonExistence(timeout: 5))
        app.buttons["reopen-tab"].tap()
        XCTAssertEqual(pages.count, 3)
        app.buttons["stack-back"].tap()
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        group.press(forDuration: 1)
        labelled("Ungroup").tap()
        expectation(for: NSPredicate(format: "count == 3"), evaluatedWith: all("tab-card"))
        waitForExpectations(timeout: 5)
    }

    func testKeyboardClosesThePageInFront() throws {
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        closeFromKeyboard { app.buttons["reopen-tab"].waitForExistence(timeout: 2) }
        expectPage("PAGE-ONE")
    }

    func testWelcomeWithLargeText() {
        app.launchEnvironment["EDEN_WELCOME"] = "1"
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        XCTAssertTrue(app.buttons["welcome-next"].waitForExistence(timeout: 8))

        app.buttons["welcome-next"].tap()
        XCTAssertTrue(app.buttons["welcome-engine"].waitForExistence(timeout: 5))

        let card = all("welcome-settings-card").firstMatch
        let sync = app.switches["welcome-sync"].firstMatch
        let originalCard = card.frame
        let originalSwitch = sync.frame
        let on = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Your tabs, pins'")).firstMatch
        let off = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Your browsing stays'")).firstMatch
        XCTAssertTrue(on.exists)
        XCTAssertFalse(off.exists)
        for (visible, hidden, value) in [(off, on, "0"), (on, off, "1")] {
            sync.switches.firstMatch.exists ? sync.switches.firstMatch.tap() : sync.tap()
            XCTAssertEqual(sync.value as? String, value)
            XCTAssertTrue(visible.waitForExistence(timeout: 3))
            XCTAssertFalse(hidden.exists)
            XCTAssertEqual(card.frame, originalCard)
            XCTAssertEqual(sync.frame, originalSwitch)
        }
        app.buttons["welcome-engine"].tap()
        XCTAssertTrue(app.buttons["Kagi"].waitForExistence(timeout: 5))

        app.buttons["Kagi"].tap()
        XCTAssertTrue(all("welcome-engine-menu").firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["welcome-engine"].label.contains("Kagi"))

        app.buttons["welcome-open"].tap()
        expectPage("Eden on the train")
    }

    func testWelcomeOpensTwoLocalPagesAndReplayLeavesThemAlone() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "Uses the phone's address bar")
        app.launchEnvironment["EDEN_WELCOME"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["welcome-next"].waitForExistence(timeout: 8))
        app.buttons["welcome-next"].tap()
        app.buttons["welcome-engine"].tap()
        XCTAssertTrue(app.buttons["Kagi"].waitForExistence(timeout: 5))

        app.buttons["Kagi"].tap()
        XCTAssertTrue(app.buttons["welcome-engine"].label.contains("Kagi"))
        XCTAssertTrue(app.buttons["welcome-open"].waitForExistence(timeout: 5))

        app.buttons["welcome-open"].tap()
        expectPage("Eden on the train")

        app.buttons["address"].swipeLeft()
        expectPage("Tabs that follow you")

        openMenu("Settings")
        let field = app.textFields["settings-search"]
        field.tap()
        field.typeText("welcome")
        app.buttons["show-welcome"].tap()
        XCTAssertTrue(app.buttons["welcome-next"].waitForExistence(timeout: 5))

        XCTAssertFalse(app.buttons["Close"].exists)
        app.buttons["welcome-next"].tap()
        XCTAssertTrue(app.buttons["welcome-engine"].label.contains("Kagi"))
        app.buttons["welcome-open"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.terminate()
        app.launchEnvironment["EDEN_FRESH"] = nil
        app.launch()
        expectPage("Tabs that follow you")
        let start = ContinuousClock.now
        showTabs()
        XCTAssertLessThan(start.duration(to: .now), .seconds(60), "XCTest waited for the toolbar blur")
        XCTAssertEqual(all("tab-card").count, 2)
    }

    func testLockedPrivateTabsCoverThePageOnReturn() throws {
        app.launch()
        openMenu("Settings")
        all("settings-tabs").firstMatch.tap()
        let toggle = app.switches["lock"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        XCTAssertEqual(toggle.value as? String, "1")

        app.buttons["Done"].firstMatch.tap()
        newPrivateTab()
        XCTAssertTrue(all("private-note").firstMatch.waitForExistence(timeout: 5))
        try open("page-one.html", showing: "PAGE-ONE")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.buttons["Unlock"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.webViews.staticTexts["PAGE-ONE"].exists)

        app.buttons["Close All Private Tabs"].tap()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.webViews.staticTexts["PAGE-ONE"].exists)
    }
}
