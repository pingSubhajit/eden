import XCTest

/// Eden for iPhone and iPad, driven as a person would: typing in the address
/// field, the tabs, a private tab, the page menu, pins, history and
/// settings. Each test
/// starts the app in a test world of its own with nothing in it (EDEN_PROBE,
/// EDEN_FRESH), so nothing of anyone's browsing is read or written. Pages come
/// from UITests/Fixtures, which scripts/test.sh serves from the Mac, and a
/// step waits for a page's own words before going on — the address field
/// says where a tab is going before the page has arrived. Only the search
/// test needs a network.
final class EdenUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment = ["EDEN_PROBE": "ui-tests", "EDEN_FRESH": "1"]
        app.launch()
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

    /// What Eden should call the device the tests run on, and what it
    /// should not.
    private let (device, otherDevice) = UIDevice.current.userInterfaceIdiom == .pad
        ? ("iPad", "iPhone") : ("iPhone", "iPad")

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
        let tabs = app.buttons["tabs"]
        _ = tabs.waitForExistence(timeout: 2)
        return tabs.exists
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

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: - the tests

    func testAnAddressOpensItsPage() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        expectAddress("localhost")
        shot("page")
        XCTAssertTrue(app.buttons["reload"].exists)
    }

    func testNewTabTilesClearTheAddressBar() throws {
        try XCTSkipUnless(overview, "Uses the phone start page")
        app.terminate()
        try seedTwoDevices()
        app.launchEnvironment["EDEN_DECK_PINS"] = try fixture("")
        app.launch()
        let mac = app.buttons["start-device-mac"]
        XCTAssertTrue(mac.waitForExistence(timeout: 8))
        let studio = app.buttons["start-device-studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 5))
        let address = app.buttons["address"]
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        shot("New tab tiles")
        let lastTile = max(mac.frame.maxY, studio.frame.maxY)
        XCTAssertGreaterThanOrEqual(address.frame.minY - lastTile, 15)
    }

    func testNewTabDeckDestinations() throws {
        try XCTSkipUnless(overview, "Uses the phone start page")
        app.terminate()
        let now = Date().timeIntervalSince1970
        app.launchEnvironment["EDEN_DECK_PINS"] = try fixture("")
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(now),"seen":\(now),"front":0,"tabs":[
          {"title":"The winter garden","url":"\(try fixture("garden.html"))","scroll":0.45}]}]
        """
        app.launch()
        let device = app.buttons["start-device-mac"]
        XCTAssertTrue(device.waitForExistence(timeout: 8))
        shot("Start before preview")
        device.tap()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        XCTAssertTrue(all("remote-preview").firstMatch.waitForExistence(timeout: 14))
        shot("Device from start")
        func returnToStart() {
            app.buttons["tabs-done"].tap()
            XCTAssertTrue(device.wait(for: \.isHittable, toEqual: true, timeout: 5))
        }
        returnToStart()

        shot("Start with destinations")
        XCTAssertFalse(app.buttons["start-shortcuts"].exists)
        XCTAssertFalse(all("often-visited").firstMatch.exists)
        app.buttons["start-pinned"].tap()
        let folder = labelled("Personal Projects")
        XCTAssertTrue(folder.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(folder.frame.midX, app.frame.midX, accuracy: 3)
        returnToStart()
        all("continue-elsewhere").firstMatch.tap()
        expectPage("The winter garden")
    }

    func testLastClosedShowsThePagePicture() throws {
        try XCTSkipUnless(overview, "Uses the phone start page")
        try open("garden.html", showing: "The winter garden")
        showTabs()
        frontCard(behind: 0).swipeUp()
        XCTAssertTrue(app.buttons["reopen-tab"].waitForExistence(timeout: 5))
        app.buttons["tabs-done"].tap()
        let card = all("last-closed").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        // The garden has green foliage on cream paper. The fallback has
        // no colour above the caption, in either appearance.
        let painted = NSPredicate { _, _ in
            guard let image = card.screenshot().image.cgImage,
                  let canvas = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8,
                                         bytesPerRow: 128, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let pixels = canvas.data?.assumingMemoryBound(to: UInt8.self) else { return false }
            canvas.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
            return (0..<(32 * 22)).filter { Int(pixels[$0 * 4 + 1]) > Int(pixels[$0 * 4 + 2]) + 15 }.count > 20
        }
        expectation(for: painted, evaluatedWith: card)
        waitForExpectations(timeout: 6)
        shot("Local closed preview")
    }

    func testLastClosedNamesTheDevice() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        showMenu()
        XCTAssertTrue(labelled("Settings").waitForExistence(timeout: 5))
        // The last one: the iPad's sidebar has a Close Tab of its own, out
        // of sight, before the menu's. By its label, as the system's menu
        // there doesn't pass its items' identifiers on.
        let close = app.buttons.matching(NSPredicate(format: "label == 'Close Tab'"))
        close.element(boundBy: close.count - 1).tap()
        let closed = all("last-closed").firstMatch
        XCTAssertTrue(closed.wait(for: \.isHittable, toEqual: true, timeout: 5))
        closed.tap()
        let page = all("last-closed-page").firstMatch
        expectation(for: NSPredicate(format: "label CONTAINS %@", "This \(device)"), evaluatedWith: page)
        waitForExpectations(timeout: 5)
        shot("Closed here")
    }

    func testDefaultBrowserCard() throws {
        app.terminate()
        app.launchEnvironment["EDEN_DEFAULT_PREVIEW"] = UUID().uuidString
        try seedReturnCards()
        app.launch()
        let later = app.buttons["default-browser-later"]
        XCTAssertTrue(later.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertEqual(all("default-browser-choose").count, 1)
        shot("New Tab invitation")
        if app.buttons["start-field"].exists {
            all("continue-elsewhere").firstMatch.tap()
            expectPage("The winter garden")
            XCTAssertTrue(later.wait(for: \.isHittable, toEqual: true, timeout: 5))
            XCTAssertLessThan(later.frame.maxY, app.buttons["column-settings"].frame.minY)
            XCTAssertLessThan(later.frame.maxX, app.webViews.firstMatch.frame.minX)
            let choose = app.buttons["default-browser-choose"]
            XCTAssertEqual(choose.frame.midX, later.frame.midX, accuracy: 1)
            XCTAssertLessThanOrEqual(choose.frame.maxY, later.frame.minY + 1)
            shot("Sidebar invitation")
        }
        later.tap()
        XCTAssertTrue(later.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launchEnvironment["EDEN_FRESH"] = nil
        app.launch()
        XCTAssertFalse(later.exists)
    }

    private func seedReturnCards() throws {
        let now = Date().timeIntervalSince1970
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(now),"seen":\(now),"front":0,
          "tabs":[{"title":"The winter garden","url":"\(try fixture("garden.html"))"}],
          "closed":[{"title":"Page One","url":"\(try fixture("page-one.html"))","at":\(now - 1)}]},
         {"device":"other","name":"Studio","kind":"mac","at":\(now - 20),"tabs":[],
          "closed":[{"title":"Page Two","url":"\(try fixture("page-two.html"))","at":\(now - 2)},
                    {"title":"On the coast","url":"\(try fixture("coast.html"))","at":\(now - 3)},
                    {"title":"Older copy","url":"\(try fixture("page-one.html"))","at":\(now - 5)}]}]
        """
    }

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

    func testPadFullPagePins() throws {
        try skipUnlessPad()
        app.terminate()
        try seedReturnCards()
        app.launchEnvironment["EDEN_DECK_PINS"] = try fixture("")
        app.launch()
        let folder = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-folder-'")).firstMatch
        XCTAssertFalse(folder.exists)
        app.buttons["hide-column"].tap()
        XCTAssertTrue(folder.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let pins = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-pin-'"))
        let mail = pins.matching(NSPredicate(format: "label BEGINSWITH 'Mail,'")).firstMatch
        let drive = pins.matching(NSPredicate(format: "label BEGINSWITH 'Drive,'")).firstMatch
        XCTAssertEqual(pins.count, 7)
        XCTAssertGreaterThanOrEqual(mail.frame.height, 44)
        XCTAssertGreaterThanOrEqual(folder.frame.minY, mail.frame.maxY)
        XCTAssertGreaterThanOrEqual(drive.frame.minY, mail.frame.maxY)
        XCTAssertEqual(folder.frame.minX, mail.frame.minX, accuracy: 1)
        XCTAssertLessThanOrEqual(folder.frame.maxY, app.buttons["show-column"].frame.minY)
        shot("Full-page pins")
        mail.press(forDuration: 1)
        tapShown("Show as Row")
        XCTAssertTrue(mail.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(mail.frame.width, drive.frame.width, accuracy: 1)
        folder.tap()
        let child = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'folder-pin-'")).firstMatch
        XCTAssertTrue(child.waitForExistence(timeout: 5))
        child.tap()
        expectPage("The winter garden")
    }

    func testPadContinueFromNewTabDialog() throws {
        try XCTSkipIf(overview, "Uses the iPad New Tab dialog")
        app.terminate()
        try seedReturnCards()
        app.launch()
        let resting = app.buttons["start-field"]
        XCTAssertTrue(resting.waitForExistence(timeout: 8))
        let centre = resting.frame.midX
        resting.tap()
        let field = app.textFields["address-field"]
        let card = app.buttons["pad-continue-mac"]
        XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(all("continue-elsewhere").firstMatch.exists)
        XCTAssertGreaterThan(card.frame.minY, field.frame.maxY)
        XCTAssertEqual(card.frame.midX, centre, accuracy: 2)
        XCTAssertLessThanOrEqual(card.frame.width, 420)
        shot("One device below the iPad field")
        field.typeText("garden")
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        app.buttons["Clear"].tap()
        XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.buttons["cancel"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.1)).tap()
        XCTAssertTrue(resting.waitForExistence(timeout: 5))
        newPrivateTab()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(card.exists)
    }

    func testFullPageContinueAndLastClosed() throws {
        try skipUnlessPad()
        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        try seedReturnCards()
        app.launchEnvironment["EDEN_DECK_PINS"] = try fixture("")
        app.launch()
        app.buttons["hide-column"].tap()
        let carry = all("continue-elsewhere").firstMatch
        let closed = all("last-closed").firstMatch
        XCTAssertTrue(app.buttons["show-column"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(closed.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(carry.isHittable)
        XCTAssertEqual(carry.frame.height, 86, accuracy: 1)
        XCTAssertEqual(closed.frame.height, carry.frame.height, accuracy: 1)
        XCTAssertEqual(closed.frame.width, carry.frame.width, accuracy: 1)
        XCTAssertLessThan(carry.frame.maxX, closed.frame.minX)
        XCTAssertTrue(closed.label.contains("Page One"))
        shot("Full-page compact cards")
        closed.tap()
        let pages = all("last-closed-page")
        XCTAssertTrue(pages.firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(pages.count, 3)
        XCTAssertTrue(pages.firstMatch.label.contains("MacBook"))
        shot("Closed pages on iPad")
        pages.firstMatch.tap()
        expectPage("PAGE-ONE")
    }

    func testPadContinueOverAPage() throws {
        try XCTSkipIf(overview, "Uses the iPad New Tab dialog")
        app.terminate()
        try seedTwoDevices()
        app.launch()
        try open("page-two.html", showing: "PAGE-TWO")
        newTab()
        let first = app.buttons["pad-continue-studio"]
        let second = app.buttons["pad-continue-mac"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertLessThan(first.frame.minX, second.frame.minX)
        XCTAssertEqual(first.frame.width, second.frame.width, accuracy: 1)
        shot("Two devices below the iPad field")
        if second.frame.midX > app.frame.maxX { first.swipeLeft() }
        second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.textFields["address-field"].waitForNonExistence(timeout: 5))
        expectPage("The winter garden")
    }

    func testContinueFromTwoDevices() throws {
        app.terminate()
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
        shot("Continue on two devices")
        second.swipeLeft()
        let closed = all("last-closed").firstMatch
        XCTAssertTrue(closed.wait(for: \.isHittable, toEqual: true, timeout: 5))
        if !second.isHittable { closed.swipeRight() }
        XCTAssertTrue(second.wait(for: \.isHittable, toEqual: true, timeout: 5))
        second.tap()
        expectPage("The winter garden")
    }

    func testReturnCardsFitBesideTheSidebar() throws {
        try XCTSkipIf(overview, "Uses the iPad sidebar")
        app.terminate()
        // The minimum width of a card follows the subheadline size.
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        try seedReturnCards()
        app.launch()
        let field = app.buttons["start-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        try XCTSkipUnless(field.frame.width >= 510, "Needs room for both cards")
        let carry = all("continue-elsewhere").firstMatch
        let closed = all("last-closed").firstMatch
        XCTAssertTrue(carry.isHittable && closed.isHittable)
        XCTAssertEqual(carry.frame.height, 86, accuracy: 1)
        XCTAssertEqual(closed.frame.height, carry.frame.height, accuracy: 1)
        XCTAssertEqual(carry.frame.minX, field.frame.minX, accuracy: 1)
        XCTAssertEqual(closed.frame.maxX, field.frame.maxX, accuracy: 1)
        XCTAssertEqual(carry.frame.width, closed.frame.width, accuracy: 1)
        XCTAssertEqual(carry.frame.midY, closed.frame.midY, accuracy: 1)
        XCTAssertLessThan(carry.frame.maxX, closed.frame.minX)
        shot("Return cards")
        closed.tap()
        let back = app.buttons["last-closed-back"]
        XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 5))
        back.tap()
        XCTAssertTrue(closed.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(carry.isHittable)
    }

    func testLastClosedAcrossDevices() throws {
        try XCTSkipUnless(overview, "Uses the phone start page")
        app.terminate()
        try seedReturnCards()
        app.launch()
        let carry = all("continue-elsewhere").firstMatch
        XCTAssertTrue(carry.waitForExistence(timeout: 6))
        XCTAssertGreaterThanOrEqual(carry.frame.height, 310)
        let mac = app.buttons["start-device-mac"]
        mac.tap()
        XCTAssertTrue(all("remote-preview").firstMatch.waitForExistence(timeout: 14))
        app.buttons["tabs-done"].tap()
        XCTAssertTrue(mac.wait(for: \.isHittable, toEqual: true, timeout: 5))
        shot("Return cards")
        carry.swipeLeft()
        let closed = all("last-closed").firstMatch
        XCTAssertTrue(closed.wait(for: \.isHittable, toEqual: true, timeout: 5))
        shot("Last closed card")
        closed.tap()
        let pages = all("last-closed-page")
        XCTAssertTrue(pages.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(pages.count, 3)
        XCTAssertTrue(pages.firstMatch.label.contains("Page One"))
        let back = app.buttons["last-closed-back"]
        XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 5))
        shot("Closed stack")
        pages.element(boundBy: 1).swipeUp()
        XCTAssertTrue(pages.element(boundBy: 2).wait(for: \.isHittable, toEqual: true, timeout: 5))
        shot("Scrolled stack")
        back.tap()
        XCTAssertTrue(closed.wait(for: \.isHittable, toEqual: true, timeout: 5))
        shot("Folded stack")
        closed.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        pages.element(boundBy: 1).swipeDown()
        XCTAssertTrue(pages.firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        pages.firstMatch.tap()
        expectPage("PAGE-ONE")
    }

    func testRepeatedNewTabDoesNotAddCards() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        try open("page-one.html", showing: "PAGE-ONE")
        for _ in 0..<3 {
            newTab()
            app.buttons["cancel"].tap()
        }
        showTabs()
        XCTAssertTrue(all("tab-card").firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(all("tab-card").count, 1)
    }

    func testSiteChipKeepsTheKeyboardAndQuery() {
        let field = app.textFields["address-field"]
        if !field.exists { app.buttons["address"].tap() }
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("wiki")
        let scope = app.buttons["search-site"]
        XCTAssertTrue(scope.waitForExistence(timeout: 5))
        scope.tap()
        let chip = app.buttons["site-chip"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        field.typeText("tides")
        XCTAssertTrue(app.staticTexts["Search Wikipedia"].waitForExistence(timeout: 5))
        shot("Site search")
        chip.tap()
        XCTAssertEqual(field.value as? String, "tides")
        XCTAssertFalse(chip.exists)
    }

    /// Words go to the search engine. Its results page is the network's: this
    /// waits for its links rather than for words it may change.
    func testWordsAreSearched() {
        go("eden browser")
        expectAddress("google.com")
        expectation(for: NSPredicate(format: "count > 0"), evaluatedWith: app.webViews.links)
        waitForExpectations(timeout: 30)
        XCTAssertFalse(all("failure").firstMatch.exists, "the results arrived")
    }

    func testBackAndForwardFollowThePages() throws {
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
            shot("back and forward")
            forward.tap()
        } else {
            expectEnabled(app.buttons["forward"])
            shot("back and forward")
            app.buttons["forward"].tap()
        }
        expectPage("PAGE-TWO")
    }

    func testNewTabFromAddressBar() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        let plus = app.buttons["bar-new-tab"]
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        if pad {
            XCTAssertFalse(plus.exists)
            app.buttons["hide-column"].tap()
        }
        XCTAssertTrue(plus.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let address = try XCTUnwrap(all("address").allElementsBoundByIndex.first { $0.isHittable })
        let end = try XCTUnwrap(all(pad ? "menu" : "tabs").allElementsBoundByIndex.first { $0.isHittable })
        XCTAssertGreaterThanOrEqual(plus.frame.width, 44)
        XCTAssertGreaterThanOrEqual(address.frame.height, 44)
        let reload = try XCTUnwrap(all("reload").allElementsBoundByIndex.first { $0.isHittable })
        XCTAssertEqual(address.frame.maxX, reload.frame.minX, accuracy: 1)
        XCTAssertGreaterThanOrEqual(plus.frame.minX, address.frame.maxX - 1)
        XCTAssertLessThanOrEqual(plus.frame.maxX, end.frame.minX + 1)
        shot("Address bar with New Tab")
        plus.tap()
        let field = app.textFields["address-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(plus.isHittable)
        XCTAssertFalse(app.buttons["Clear"].exists)
        try open("page-two.html", showing: "PAGE-TWO")
        plus.press(forDuration: 1)
        tapShown("New Private Tab")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        try open("page-one.html", showing: "PAGE-ONE")
        XCTAssertTrue(plus.wait(for: \.label, toEqual: "New Private Tab", timeout: 5))
        shot("Private address bar")
        plus.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        try open("page-two.html", showing: "PAGE-TWO")
        XCTAssertEqual(plus.label, "New Private Tab")
    }

    /// iPhone's controls shrink to the site's name while a page is read on
    /// down, and come back in full for a tap on it, or a look back up.
    func testTheBarShrinksWhileReading() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "The iPhone's bar")
        try open("tall.html", showing: "TOP-TEXT")
        shot("bar in full")
        let page = app.webViews.firstMatch
        let tucked = app.buttons["address-tucked"]
        // Read slowly through the fold before testing a fling.
        let from = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -85)),
                   withVelocity: XCUIGestureVelocity(90), thenHoldForDuration: 0.2)
        XCTAssertTrue(tucked.waitForExistence(timeout: 5), "shrunk while reading on")
        sleep(1)
        let controls = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["back", "tabs", "bar-new-tab"]))
        XCTAssertEqual(controls.count, 0, "No folded button takes accessibility focus")
        shot("bar shrunk")
        tucked.tap()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5), "back in full for a tap")
        page.swipeUp()
        XCTAssertTrue(tucked.waitForExistence(timeout: 5))
        // Held folded, it opens with the page menu.
        sleep(1)
        tucked.press(forDuration: 0.6)
        XCTAssertTrue(all("page-menu").firstMatch.waitForExistence(timeout: 5), "the page menu, held folded")
        XCTAssertTrue(app.buttons["address"].exists, "unfolded with it")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        // Back up the page a way, and on down it again.
        page.swipeDown()
        page.swipeUp()
        XCTAssertTrue(tucked.waitForExistence(timeout: 5))
        page.swipeDown()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5), "back in full looking back up")
        // Shrunk and grown again, the tabs still open.
        sleep(1)
        app.buttons["tabs"].tap()
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5), "the tabs open after shrinking")
    }

    /// iPhone's bar walks between tabs with a sideways swipe, the page
    /// following, and a swipe up brings up the tabs.
    func testTheBarWalksBetweenTabsAndLiftsThem() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad's tabs are in the sidebar")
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

    /// Turned with the deck open, the cards change size and the same one
    /// stays in front.
    func testTurningThePhoneKeepsTheCardInFront() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        for name in ["one", "two", "one", "two"] {
            try open("page-\(name).html", showing: "PAGE-" + name.uppercased())
            newTab()
        }
        try open("tall.html", showing: "TOP-TEXT")
        showTabs()
        let title = try XCTUnwrap(all("tab-card").allElementsBoundByIndex.min {
            abs($0.frame.midX - app.frame.midX) < abs($1.frame.midX - app.frame.midX)
        }, "a card in front").label
        defer { XCUIDevice.shared.orientation = .portrait }
        for turn in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = turn
            sleep(1)
            let front = all("tab-card").matching(NSPredicate(format: "label == %@", title)).firstMatch
            XCTAssertEqual(front.frame.midX, app.frame.midX, accuracy: 8, "still in front")
            shot(turn == .portrait ? "deck, turned back" : "deck, turned")
        }
    }

    /// iPhone's deck follows the finger both ways: lifted a little and let
    /// go it goes back to the page, lifted far enough it stays; a card
    /// pulled down a little stays in the deck, pulled far enough it opens.
    func testTheDeckFollowsTheFinger() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad's tabs are in the sidebar")
        try open("page-one.html", showing: "PAGE-ONE")
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        let pill = app.buttons["address"]
        /// The pill lifted `up` points, slowly, and held still before
        /// letting go, so where it was, not its speed, decides.
        func lift(_ up: CGFloat) {
            XCTAssertTrue(pill.waitForExistence(timeout: 5), "the pill, to lift")
            let from = pill.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -up)),
                       withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        lift(40)
        sleep(1)
        XCTAssertFalse(app.buttons["tabs-done"].exists, "a little lift goes back to the page")
        expectPage("PAGE-TWO")
        lift(160)
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5), "lifted far enough, the deck stays")
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: all("tab-card"))
        waitForExpectations(timeout: 5)
        shot("deck, lifted")

        /// The front card pulled down `down` points, slowly, held still.
        func pull(_ down: CGFloat) {
            let card = frontCard(behind: 0)
            let from = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: down)),
                       withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        pull(30)
        sleep(1)
        XCTAssertTrue(app.buttons["tabs-done"].exists, "a little pull stays in the deck")
        pull(180)
        expectPage("PAGE-TWO")
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5), "pulled far enough, the page is back")
        XCTAssertFalse(app.buttons["tabs-done"].exists)

        // A tap brings the deck all the way, and Done takes it away.
        app.buttons["tabs"].tap()
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5))
        app.buttons["tabs-done"].tap()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
        expectPage("PAGE-TWO")
    }

    /// iPhone's tabs: the overview of cards. iPad has its sidebar instead.
    func testTabsOpenSwitchAndClose() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad shows its tabs in the sidebar")
        try open("page-one.html", showing: "PAGE-ONE")
        XCTAssertEqual(app.buttons["tabs"].label, "Tabs")
        app.buttons["tabs"].tap()
        XCTAssertTrue(app.buttons["new-tab"].waitForExistence(timeout: 5))
        shot("tabs")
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

    /// iPhone's overview, as the iPhone's app switcher: the deck, a card
    /// thrown up and away and brought back with Reopen, and the private room.
    func testTheDeckClosesReopensAndChangesRoom() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad shows its tabs in the sidebar")
        try open("page-one.html", showing: "PAGE-ONE")
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        app.buttons["tabs"].tap()
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5))
        let cards = all("tab-card")
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: cards)
        waitForExpectations(timeout: 5)
        shot("deck")

        // The one behind, brought forward; thrown up, it goes, and Reopen
        // brings it back.
        frontCard(behind: 1).swipeUp()
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: cards)
        waitForExpectations(timeout: 5)
        let reopen = app.buttons["reopen-tab"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 5))
        shot("closed, reopen offered")
        reopen.tap()
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: cards)
        waitForExpectations(timeout: 5)

        // The private room, dark and empty.
        app.buttons["room-private"].tap()
        expectation(for: NSPredicate(format: "count == 0"), evaluatedWith: cards)
        waitForExpectations(timeout: 5)
        shot("private room")
        app.buttons["room-tabs"].tap()
        app.buttons["tabs-done"].tap()
        expectPage("PAGE-TWO")

        // The empty room's New Tab, as the bar's +: the field up to type in.
        app.buttons["tabs"].tap()
        XCTAssertTrue(app.buttons["tabs-done"].waitForExistence(timeout: 5))
        app.buttons["room-private"].tap()
        let fresh = app.buttons["empty-new-tab"]
        XCTAssertTrue(fresh.waitForExistence(timeout: 5))
        fresh.tap()
        XCTAssertTrue(app.textFields["address-field"].waitForExistence(timeout: 5), "the field up for the new tab")
        app.buttons["cancel"].tap()
    }

    func testSwitchBetweenPopulatedRooms() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        try open("page-one.html", showing: "PAGE-ONE")
        newPrivateTab()
        try open("page-two.html", showing: "PAGE-TWO")
        showTabs()

        let cards = all("tab-card")
        func checkRoom(_ title: String) {
            XCTAssertTrue(cards.firstMatch.wait(for: \.label, toEqual: title, timeout: 5))
            XCTAssertEqual(cards.count, 1)
            XCTAssertTrue(cards.firstMatch.isHittable)
            XCTAssertEqual(cards.firstMatch.frame.midX, app.frame.midX, accuracy: 8)
        }
        checkRoom("Page Two")
        app.buttons["room-tabs"].tap()
        checkRoom("Page One")
        app.buttons["room-private"].tap()
        checkRoom("Page Two")
        cards.firstMatch.tap()
        expectPage("PAGE-TWO")
    }

    /// The deck's More menu: a page thrown away comes back from Recently
    /// Closed, Settings opens over the deck, and Close All Tabs asks first,
    /// then leaves the room empty.
    func testTheDecksMoreMenuReopensAndClosesAll() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad shows its tabs in the sidebar")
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
        shot("recently closed")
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
        shot("close all asks")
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

    /// At a page's end, as in Safari: reading on to it leaves the controls
    /// shrunk; pulling the page on past its end brings them back in full,
    /// and they stay so through another pull.
    func testTheBarComesBackAtThePagesEndAndStays() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "The iPhone's bar")
        try open("tall.html", showing: "TOP-TEXT")
        let page = app.webViews.firstMatch
        page.swipeUp()
        XCTAssertTrue(app.buttons["address-tucked"].waitForExistence(timeout: 5), "shrunk while reading on")
        let bottom = app.webViews.staticTexts["BOTTOM-TEXT"]
        for _ in 0..<10 where !bottom.isHittable { page.swipeUp() }
        sleep(1)
        XCTAssertTrue(app.buttons["address-tucked"].exists, "still shrunk, having read on to the end")
        func pull() {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)),
                       withVelocity: XCUIGestureVelocity(400), thenHoldForDuration: 0.3)
            sleep(1)
        }
        pull()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5), "in full, pulled on past the end")
        pull()
        XCTAssertTrue(app.buttons["address"].exists, "still in full after another pull")
        XCTAssertFalse(app.buttons["address-tucked"].exists)
        shot("at the end")
    }

    // MARK: the iPad's column

    private func skipUnlessPad() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "The iPad's column")
    }

    func testPadMarksRemoteTabsAlreadyOpenHere() throws {
        try skipUnlessPad()
        app.terminate()
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"Office","kind":"mac","at":\(Date().timeIntervalSince1970),"front":0,"tabs":[
          {"title":"Garden","url":"https://garden.example/"}]}]
        """
        app.launch()
        let device = all("sidebar-device").firstMatch
        XCTAssertTrue(device.waitForExistence(timeout: 8))
        device.tap()
        let row = all("other-tab").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.label, "Garden")
        device.press(forDuration: 1)
        tapShown("Open All Here")
        XCTAssertTrue(row.wait(for: \.label, toEqual: "Garden, open here", timeout: 5))
        shot("Open here dot")
        app.buttons["sidebar-clear"].tap()
        XCTAssertTrue(row.wait(for: \.label, toEqual: "Garden", timeout: 5))
    }

    func testPadDeviceActionsAndSelection() throws {
        try skipUnlessPad()
        app.terminate()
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
        shot("pad")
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
        try open("tall.html", showing: "TOP-TEXT")
        app.buttons["hide-column"].tap()
        let show = app.buttons["show-column"]
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["hide-column"].wait(for: \.isHittable, toEqual: false, timeout: 5))
        XCTAssertEqual(app.webViews.firstMatch.frame.width, app.frame.width, accuracy: 1, "the page has the whole window")
        shot("column away")
        app.webViews.firstMatch.swipeUp()
        let tucked = app.buttons["address-tucked"]
        XCTAssertTrue(tucked.waitForExistence(timeout: 5), "the pill folds to the name")
        XCTAssertFalse(show.exists, "and its buttons go")
        XCTAssertFalse(app.buttons["bar-new-tab"].exists)
        shot("pill folded")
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

    /// From the bar the column comes over the page, which stays as it is,
    /// and goes again once a page is chosen or the page behind is tapped. It
    /// can be kept open there.
    func testTheHiddenColumnComesOverThePage() throws {
        try skipUnlessPad()
        try open("page-one.html", showing: "PAGE-ONE")
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        app.buttons["hide-column"].tap()
        let show = app.buttons["show-column"], keep = app.buttons["keep-column"], page = app.webViews.firstMatch
        func openOver() {
            XCTAssertTrue(show.wait(for: \.isHittable, toEqual: true, timeout: 5), "the bar's button")
            show.tap()
            XCTAssertTrue(keep.wait(for: \.isHittable, toEqual: true, timeout: 5), "the column over the page")
        }
        func expectAway(_ why: String) {
            XCTAssertTrue(show.wait(for: \.isHittable, toEqual: true, timeout: 5), why)
            XCTAssertFalse(keep.isHittable, why)
        }
        openOver()
        XCTAssertEqual(page.frame.width, app.frame.width, accuracy: 1, "the page isn't moved over")
        shot("column over the page")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.6)).tap()
        expectAway("a tap on the page")
        openOver()
        // Which the system takes for Escape: XCTest sends no .escape here.
        app.typeKey(".", modifierFlags: .command)
        expectAway("Escape")
        openOver()
        all("tab-row").element(boundBy: 0).tap()
        expectPage("PAGE-ONE")
        expectAway("a tab chosen")
        // Typed in from the column's own address, it stays until that goes
        // somewhere.
        openOver()
        let address = try XCTUnwrap(all("address").allElementsBoundByIndex.first { $0.isHittable }, "the column's address")
        address.tap()
        let field = app.textFields["address-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.typeKey(".", modifierFlags: .command)
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(keep.isHittable, "typing given up leaves it")
        address.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(try fixture("page-two.html") + "\n")
        expectPage("PAGE-TWO")
        expectAway("an address gone to")
        openOver()
        app.typeKey("1", modifierFlags: .command)
        expectAway("a tab chosen from the keyboard")
        openOver()
        keep.tap()
        XCTAssertTrue(app.buttons["hide-column"].wait(for: \.isHittable, toEqual: true, timeout: 5), "kept open")
        XCTAssertTrue(show.waitForNonExistence(timeout: 5), "with no bar")
        XCTAssertLessThan(page.frame.width, app.frame.width - 200, "the page beside it")
        shot("column kept open")
    }


    /// The arrow keys move through what the field offers, and Return takes
    /// the one marked.
    func testThePadsFieldTakesTheKeys() throws {
        try skipUnlessPad()
        try open("page-one.html", showing: "PAGE-ONE")
        try open("page-two.html", showing: "PAGE-TWO")
        app.typeKey("t", modifierFlags: .command)
        let field = app.textFields["address-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("page")
        let rows = all("suggestion")
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 5))
        let wanted = try XCTUnwrap((0..<rows.count).first { rows.element(boundBy: $0).label.contains("page-one") }, "the page visited")
        for _ in 0..<wanted { app.typeKey(.downArrow, modifierFlags: []) }
        shot("marked")
        // Not .return, which XCTest never sends here.
        app.typeKey("\n", modifierFlags: [])
        expectPage("PAGE-ONE")
    }

    func testPadMenuCommandsOpenSheetsInTheSameWindow() throws {
        try skipUnlessPad()
        app.typeKey("y", modifierFlags: .command)
        XCTAssertTrue(all("history-title").firstMatch.waitForExistence(timeout: 5))
        app.typeKey("y", modifierFlags: .command)
        XCTAssertEqual(all("tab-row").matching(NSPredicate(format: "label CONTAINS %@", "History")).count, 1)
        app.typeKey("f", modifierFlags: .command)
        app.typeText("example")
        XCTAssertTrue(labelled("Nothing Found").waitForExistence(timeout: 5))
        app.typeKey("w", modifierFlags: .command)
        for (key, modifiers, title) in [("j", XCUIElement.KeyModifierFlags([.command, .shift]), "Downloads"),
                                        (",", .command, "Settings")] {
            app.typeKey(key, modifierFlags: modifiers)
            let bar = app.navigationBars[title]
            XCTAssertTrue(bar.waitForExistence(timeout: 5), title)
            bar.buttons["Done"].tap()
            XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        }
    }

    /// A shortcut pressed right after changing tabs is for the tab now in
    /// front, not the one just left.
    func testShortcutsTakeTheTabInFront() throws {
        try skipUnlessPad()
        try open("page-one.html", showing: "PAGE-ONE")
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        for name in ["Page One", "Page Two", "Page One", "Page Two"] {
            all("tab-row").matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.tap()
            app.typeKey("d", modifierFlags: .command)
            let pinned = app.buttons["\(name), pinned"]
            XCTAssertTrue(pinned.waitForExistence(timeout: 5), "\(name) is the one pinned")
            app.typeKey("d", modifierFlags: .command)
            XCTAssertTrue(pinned.waitForNonExistence(timeout: 5), "and unpinned")
        }
    }

    /// A tab carried up to the head of the column is pinned as a square, and
    /// let go of under the line, a tab again.
    func testDraggingInThePadsColumnPinsAndUnpins() throws {
        try skipUnlessPad()
        try open("page-one.html", showing: "PAGE-ONE")
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        let rows = all("tab-row")
        XCTAssertEqual(rows.count, 2)
        let address = app.buttons["address"]
        let head = address.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 1)).withOffset(CGVector(dx: 0, dy: 34))
        // Held long enough to lift the row, and not so long that its menu
        // opens instead.
        rows.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            .press(forDuration: 0.6, thenDragTo: head, withVelocity: .slow, thenHoldForDuration: 0.6)
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: pinTiles)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(pinTiles.firstMatch.frame.height, 50, accuracy: 1, "a square, not a row")
        shot("pinned by dragging")
        expectPage("PAGE-TWO")
        let last = rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 1.4))
        pinTiles.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.6, thenDragTo: last, withVelocity: .slow, thenHoldForDuration: 0.6)
        expectation(for: NSPredicate(format: "count == 0"), evaluatedWith: pinTiles)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(rows.count, 2)
        expectPage("PAGE-TWO")
    }

    /// The column swiped sideways goes from one space to the next.
    func testSwipingThePadsColumnChangesSpace() throws {
        try skipUnlessPad()
        turnOn("uses-spaces")
        try open("page-one.html", showing: "PAGE-ONE")
        makeWorkSpace()
        try open("page-two.html", showing: "PAGE-TWO")
        let switcher = app.buttons["space-switcher"]
        let row = app.buttons["new-tab"].firstMatch
        let from = row.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 190, dy: 0)))
        XCTAssertTrue(switcher.wait(for: \.label, toEqual: "Space: Personal", timeout: 5))
        expectPage("PAGE-ONE")
        app.typeKey("2", modifierFlags: .control)
        XCTAssertTrue(switcher.wait(for: \.label, toEqual: "Space: Work", timeout: 5))
        expectPage("PAGE-TWO")
    }

    @MainActor
    func testPrivateTabsNeverAskForASiteIcon() async throws {
        let fixture = try fixture("icon-check")
        try XCTSkipUnless(URL(string: fixture)?.host == "localhost", "Uses the simulator's loopback address")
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
        newPrivateTab()
        XCTAssertTrue(all("private-note").firstMatch.waitForExistence(timeout: 5))
        shot("private")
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
        try open("download.html", showing: "DOWNLOAD-PAGE")
        app.webViews.links["Get the notes"].tap()
        XCTAssertTrue(app.staticTexts["Downloaded notes.zip"].waitForExistence(timeout: 10), "the download is said")
        shot("downloaded")
        // The page it came from stays.
        expectPage("DOWNLOAD-PAGE")
        openMenu("Downloads")
        XCTAssertTrue(app.navigationBars["Downloads"].waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: all("download-row"))
        waitForExpectations(timeout: 5)
        shot("downloads")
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

    func testAPageThatDoesntArriveSaysWhyAndTriesAgain() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        go("http://eden-test.invalid/")
        XCTAssertTrue(app.staticTexts["This site can't be found."].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Check the address."].exists)
        XCTAssertTrue(app.staticTexts["eden-test.invalid"].exists, "the address it was going to")
        shot("not-found")
        app.buttons["try-again"].tap()
        XCTAssertTrue(app.staticTexts["This site can't be found."].waitForExistence(timeout: 20), "tried there again")
        XCTAssertFalse(app.webViews.staticTexts["PAGE-ONE"].exists, "not the page before")
        // Nothing listening there: a site that isn't answering.
        go("http://127.0.0.1:65439/")
        XCTAssertTrue(app.staticTexts["This site isn't answering."].waitForExistence(timeout: 20))
        // Back where it can: the page again.
        try open("page-one.html", showing: "PAGE-ONE")
        XCTAssertFalse(all("failure").firstMatch.exists)
    }

    /// A link held shows its page in a preview: kept as a tab behind, or
    /// tapped to go there.
    func testALinkHeldIsPreviewed() throws {
        try open("links.html", showing: "LINKS-PAGE")
        app.webViews.links["To page two"].press(forDuration: 1)
        let preview = all("link-preview").firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5), "the preview is up")
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Page Two"), evaluatedWith: preview)
        waitForExpectations(timeout: 10)
        shot("link-preview")
        // Kept as a tab behind this one.
        all("preview-new-tab").firstMatch.tap()
        expectGoneElement(preview)
        expectPage("LINKS-PAGE")
        // Held again, and tapped: the page goes there.
        app.webViews.links["To page two"].press(forDuration: 1)
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Page Two"), evaluatedWith: preview)
        waitForExpectations(timeout: 10)
        preview.tap()
        expectGoneElement(preview)
        expectPage("PAGE-TWO")
        XCTAssertFalse(app.webViews.staticTexts["LINKS-PAGE"].exists)
        if overview {
            app.buttons["tabs"].tap()
            expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: all("tab-card"))
            waitForExpectations(timeout: 5)
        }
    }

    private func expectGoneElement(_ element: XCUIElement, timeout: TimeInterval = 5) {
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    /// The page menu: a tap outside puts it away, the address card types
    /// over the address, and Find on Page brings up the find bar, the bar
    /// stepping aside for it and coming back once it has gone.
    func testThePageMenuFindsOnThePage() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        showMenu()
        shot("page menu")
        // The iPhone's page menu, held up out of the pill; the iPad's More
        // menu has no address of its own.
        if overview {
            let address = app.buttons["menu-address"]
            XCTAssertTrue(address.waitForExistence(timeout: 5))
            XCTAssertTrue(address.label.contains("localhost"), address.label)
            // A tap on the page above it puts it away.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
            expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: all("page-menu").firstMatch)
            waitForExpectations(timeout: 5)
            // The address card types over the address.
            showMenu()
            app.buttons["menu-address"].tap()
            XCTAssertTrue(app.textFields["address-field"].waitForExistence(timeout: 5), "typing over the address")
            app.buttons["cancel"].tap()
            XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
            showMenu()
        }
        if overview {
            let find = app.buttons["find"]
            XCTAssertTrue(find.waitForExistence(timeout: 5))
            find.tap()
        } else {
            tapShown("Find on Page")
        }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the find bar is up")
        field.typeText("PAGE")
        shot("finding")
        guard overview else { return }
        let pill = app.buttons["address"]
        XCTAssertFalse(pill.exists && pill.isHittable, "the bar steps aside")
        app.buttons["Close"].firstMatch.tap()
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: pill)
        waitForExpectations(timeout: 5)
    }

    func testReadingModeShowsTheArticleAloneUntilLeft() throws {
        try open("article.html", showing: "ARTICLE-START")
        expectPage("NAV-HOME")
        openMenu("Reading Mode")
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.webViews.staticTexts["NAV-HOME"])
        waitForExpectations(timeout: 10)
        expectPage("ARTICLE-START")
        shot("reading")
        openMenu("Leave Reading Mode")
        expectPage("NAV-HOME")
        // A page with nothing to read says so.
        try open("page-one.html", showing: "PAGE-ONE")
        openMenu("Reading Mode")
        let toast = app.descendants(matching: .any)["toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        XCTAssertEqual(toast.label, "Nothing to read on this page")
    }

    func testAThingHiddenByTouchStaysHiddenUntilRestored() throws {
        try open("hide.html", showing: "BANNER-TEXT")
        openMenu("Hide Elements…")
        XCTAssertTrue(app.descendants(matching: .any)["hiding-bar"].waitForExistence(timeout: 5))
        app.webViews.staticTexts["BANNER-TEXT"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["hiding-offer"].waitForExistence(timeout: 5), "the tap offers it")
        shot("offered")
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

    /// Picking takes taps, never the page's scrolling: a page still scrolls
    /// under a finger while picking, and a tap down there offers what it hit.
    func testAPageStillScrollsWhilePickingByTouch() throws {
        try open("tall.html", showing: "TOP-TEXT")
        openMenu("Hide Elements…")
        XCTAssertTrue(all("hiding-bar").firstMatch.waitForExistence(timeout: 5))
        let bottom = app.webViews.staticTexts["BOTTOM-TEXT"]
        let page = app.webViews.firstMatch
        for _ in 0..<8 where !bottom.isHittable { page.swipeUp() }
        shot("scrolled while picking")
        XCTAssertTrue(bottom.isHittable, "scrolled to the bottom while picking")
        XCTAssertFalse(all("hiding-offer").firstMatch.exists, "a swipe offers nothing")
        bottom.tap()
        let offer = all("hiding-offer").firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 5), "the tap offers it")
        XCTAssertTrue(offer.label.contains("BOTTOM-TEXT"), offer.label)
        app.buttons["hide-cancel"].tap()
        app.buttons["hide-done"].tap()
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

    func testHoldingACardDuplicatesItWithoutReplacingThePage() throws {
        try XCTSkipUnless(overview, "The phone deck")
        try open("page-one.html", showing: "PAGE-ONE")
        showTabs()
        let card = frontCard(behind: 0)
        card.press(forDuration: 1)
        let duplicate = labelled("Duplicate")
        XCTAssertTrue(duplicate.waitForExistence(timeout: 5))
        shot("tab-actions")
        duplicate.tap()
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: all("tab-card"))
        waitForExpectations(timeout: 5)
        hideTabs()
        expectPage("PAGE-ONE")
    }

    private func makeWorkSpace() {
        showTabs()
        manageSpaces()
        shot("Space switcher")
        app.buttons["space-new"].tap()
        let name = app.textFields["space-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Work\n")
        app.buttons["Green"].tap()
        shot("New Space")
        app.buttons["space-save"].tap()
        XCTAssertTrue(app.buttons["space-switcher"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["space-switcher"].label, "Space: Work")
        shot("work")
        hideTabs()
    }

    func testSpaceKeepsFetchSignInAfterBackgrounding() throws {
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

    func testNewSpaceFromSettingsUsesTheSidebar() throws {
        try skipUnlessPad()
        turnOn("uses-spaces")
        openMenu("Settings")
        all("settings-spaces").firstMatch.tap()
        all("setting-manageSpaces").firstMatch.tap()
        app.buttons["space-new"].tap()
        let name = app.textFields["space-name"]
        XCTAssertTrue(name.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertLessThan(name.frame.maxX, app.frame.width / 2)
        XCTAssertFalse(app.buttons["space-save"].isEnabled)
        app.buttons["space-icon"].tap()
        app.buttons["panel-close"].tap()
        XCTAssertTrue(app.buttons["space-switcher"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    func testNewSpaceInSidebarCanBeCancelled() throws {
        try skipUnlessPad()
        turnOn("uses-spaces")
        try open("page-one.html", showing: "PAGE-ONE")
        manageSpaces()
        let create = app.buttons["space-new"]
        XCTAssertTrue(create.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertLessThan(create.frame.maxX, app.frame.midX)
        XCTAssertGreaterThan(create.frame.midY, app.frame.midY)
        shot("Sidebar popover")
        create.tap()
        let name = app.textFields["space-name"]
        XCTAssertTrue(name.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertLessThan(name.frame.maxX, app.frame.width / 2)
        name.tap()
        name.typeText("Draft\n")
        app.buttons["Green"].tap()
        expectPage("PAGE-ONE")
        let sharing = app.switches["space-share-signins"].firstMatch
        XCTAssertGreaterThan(sharing.frame.minY, all("theme-grain").firstMatch.frame.maxY)
        shot("Sidebar preview")
        app.buttons["panel-close"].tap()
        let chip = app.buttons["space-switcher"]
        XCTAssertTrue(chip.wait(for: \.label, toEqual: "Space: Personal", timeout: 5))
        expectPage("PAGE-ONE")
        manageSpaces()
        XCTAssertTrue(app.buttons["space-new"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'space-option-'")).count, 1)
    }

    func testPhoneSpaceDrawerAndNameFocus() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "Phone drawer")
        turnOn("uses-spaces")
        showTabs()
        app.buttons["space-switcher"].tap()
        let new = app.buttons["space-new"]
        XCTAssertTrue(new.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let heading = app.staticTexts["Spaces"].firstMatch
        XCTAssertFalse(app.buttons["space-profile"].exists)
        let current = app.buttons["space-option-00000000-0000-0000-0000-000000000001"]
        // List exposes the entire row as a button, including its 22-point inset.
        XCTAssertEqual(heading.frame.minX, current.frame.minX + 22, accuracy: 2)
        XCTAssertEqual(new.frame.minX, current.frame.minX, accuracy: 2)
        XCTAssertLessThan(app.frame.maxY - heading.frame.minY, 220)
        shot("Phone space drawer")
        new.tap()
        let field = app.textFields["space-name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["space-save"].isEnabled)
        shot("Name ready to type")
        field.typeText("Garden")
        let icon = app.buttons["space-icon"]
        XCTAssertLessThan(icon.frame.maxX, field.frame.minX)
        icon.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["Code"].tap()
        XCTAssertTrue(app.buttons["Green"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(field.value as? String, "Garden")
        shot("Icon selected")
        app.buttons["panel-close"].tap()
        XCTAssertTrue(new.waitForExistence(timeout: 5))
        XCTAssertTrue(current.isSelected)
        app.buttons["Edit"].firstMatch.tap()
        current.tap()
        XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(field.value as? String, "Personal")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
    }

    func testSpaceSharingStaysInPlace() {
        turnOn("uses-spaces")
        showTabs()
        app.buttons["space-switcher"].tap()
        app.buttons["space-new"].tap()
        let name = app.textFields["space-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Garden\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        let sharing = app.switches["space-share-signins"].firstMatch
        XCTAssertTrue(sharing.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let frame = sharing.frame
        XCTAssertGreaterThanOrEqual(frame.height, 44)
        XCTAssertEqual(sharing.value as? String, "0")
        shot("Separate sign-ins")
        sharing.tap()
        XCTAssertEqual(sharing.value as? String, "1")
        XCTAssertEqual(sharing.frame, frame)
        shot("Shared sign-ins")
        sharing.tap()
        XCTAssertEqual(sharing.value as? String, "0")
        XCTAssertEqual(sharing.frame, frame)
    }

    func testSwipeSpaceSwatches() {
        turnOn("uses-spaces")
        showTabs()
        app.buttons["space-switcher"].tap()
        app.buttons["space-new"].tap()
        let name = app.textFields["space-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Garden\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        let green = app.buttons["Green"]
        XCTAssertTrue(green.wait(for: \.isHittable, toEqual: true, timeout: 5))
        green.tap()
        XCTAssertTrue(green.isSelected)
        XCTAssertGreaterThanOrEqual(green.frame.height, 43)
        shot("Solid swatches")

        let previous = app.buttons["Previous colours"]
        let next = app.buttons["Next colours"]
        let left = previous.coordinate(withNormalizedOffset: CGVector(dx: 1.5, dy: 0.5))
        let right = next.coordinate(withNormalizedOffset: CGVector(dx: -0.5, dy: 0.5))
        right.press(forDuration: 0.05, thenDragTo: left)
        let orchard = app.buttons["Orchard"]
        XCTAssertTrue(orchard.wait(for: \.isHittable, toEqual: true, timeout: 5))
        shot("Gradient swatches")
        left.press(forDuration: 0.05, thenDragTo: right)
        XCTAssertTrue(green.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(green.isSelected)
        XCTAssertFalse(previous.isEnabled)
        next.tap()
        orchard.tap()
        XCTAssertTrue(orchard.isSelected)
        for colour in ["Amber", "Cyan", "Sand"] {
            right.press(forDuration: 0.05, thenDragTo: left)
            XCTAssertTrue(app.buttons[colour].wait(for: \.isHittable, toEqual: true, timeout: 5))
        }
        XCTAssertFalse(next.isEnabled)
        shot("Last swatches")
        app.buttons["Sand"].tap()
        previous.tap()
        XCTAssertTrue(app.buttons["Cyan"].wait(for: \.isHittable, toEqual: true, timeout: 5))

        if UIDevice.current.userInterfaceIdiom == .phone {
            defer { XCUIDevice.shared.orientation = .portrait }
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(app.buttons["Cyan"].wait(for: \.isHittable, toEqual: true, timeout: 5))
            let landscape = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            landscape.name = "Landscape swatches"
            landscape.lifetime = .keepAlways
            add(landscape)
        }
    }

    func testAdjustSpaceBackground() {
        turnOn("uses-spaces")
        showTabs()
        app.buttons["space-switcher"].tap()
        app.buttons["space-new"].tap()
        let name = app.textFields["space-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Orchard\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["Next colours"].tap()
        let orchard = app.buttons["Orchard"]
        orchard.tap()
        XCTAssertTrue(orchard.wait(for: \.isSelected, toEqual: true, timeout: 5))
        let grain = all("theme-grain").firstMatch
        defer { XCUIDevice.shared.orientation = .portrait }
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(grain.wait(for: \.isHittable, toEqual: true, timeout: 5))
            XCTAssertTrue(app.buttons["Add a Colour"].isHittable)
            shot("Adjustments in landscape")
        }
        grain.tap()
        XCTAssertEqual(grain.value as? String, "Grain, 10 of 15")
        all("gradient-direction").firstMatch.tap()
        app.buttons["Add a Colour"].tap()
        app.buttons["Change harmony"].tap()
        let opacity = all("theme-opacity").firstMatch
        opacity.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        let savedOpacity = opacity.value as? String
        XCTAssertNotNil(savedOpacity)
        shot("Custom gradient")
        let save = app.buttons["space-save"]
        XCTAssertEqual(save.label, "Create")
        XCTAssertGreaterThanOrEqual(save.frame.width, 48)
        XCTAssertGreaterThanOrEqual(save.frame.height, 48)
        save.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.15)).tap()
        let chip = app.buttons["space-switcher"]
        XCTAssertTrue(chip.wait(for: \.label, toEqual: "Space: Orchard", timeout: 5))
        XCUIDevice.shared.orientation = .portrait
        shot("Adjusted space")
        chip.tap()
        app.buttons["Edit"].firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'space-option-' AND label BEGINSWITH 'Orchard'")).firstMatch.tap()
        XCTAssertTrue(grain.waitForExistence(timeout: 5))
        XCTAssertEqual(grain.value as? String, "Grain, 10 of 15")
        XCTAssertEqual(opacity.value as? String, savedOpacity)
        XCTAssertEqual(all("gradient-direction").firstMatch.value as? String, "180°")
        XCTAssertFalse(app.buttons["Add a Colour"].isEnabled)
        app.buttons["Remove Last Colour"].tap()
        XCTAssertTrue(app.buttons["Add a Colour"].isEnabled)
        XCTAssertEqual(save.label, "Save")
        grain.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(grain.value as? String, "Grain, 4 of 15")
        shot("Edit space checkmark")
        save.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.85)).tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
    }

    func testSwitchProfilesFromTabs() throws {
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
            shot("Studio in landscape")
        }
        XCTAssertTrue(current.wait(for: \.isHittable, toEqual: true, timeout: 5))
        current.tap()
        let personal = app.buttons["space-option-00000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(personal.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(personal.label, "Personal")
        shot("Spaces from both profiles")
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
        shot("Profile attached to new space")
        app.buttons["space-save"].tap()
        showTabs()
        XCTAssertTrue(current.wait(for: \.label, toEqual: "Space: Research", timeout: 5))
        current.tap()
        let research = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'space-option-' AND label BEGINSWITH 'Research'")).firstMatch
        XCTAssertTrue(research.waitForExistence(timeout: 5))
        XCTAssertFalse(research.label.contains("Studio"))
        XCTAssertTrue(research.isSelected)
        shot("All spaces")
        app.buttons["Edit"].firstMatch.tap()
        research.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Research")
        XCTAssertTrue(all("space-attached-profile").firstMatch.waitForExistence(timeout: 5))
        shot("Profile shown in editor")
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
        try open("page-one.html", showing: "PAGE-ONE")
        openMenu("Pin Tab")
        showTabs()
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: pinTiles)
        waitForExpectations(timeout: 5)
        shot("pinned")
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

    /// A pinned row into a folder of its own, from the pin's menu: the
    /// folder stands among the pins in its place and opens to its row; on
    /// the iPhone a new tab's start page shows it with the pins.
    func testAFolderHoldsAPinAndTheStartPageShowsIt() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        openMenu("Pin Tab")
        openPinMenu()
        tapPinItem("pin-new-folder", "New Folder…")
        // The alert's own field and button: an identifier given inside an
        // alert doesn't reach the tests.
        let ask = app.alerts["New Folder"]
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "the folder's name asked for")
        ask.textFields.firstMatch.typeText("Reading")
        ask.buttons["Create"].tap()
        // Asked before the tabs open, which put the Tabs button it looks for
        // away.
        let onPhone = overview
        showTabs()
        if onPhone {
            // The current page is already inside Reading. Back shows
            // the folder in its place among the other pins.
            let back = app.buttons["stack-back"]
            XCTAssertTrue(back.waitForExistence(timeout: 5))
            XCTAssertEqual(back.frame.width, 44, accuracy: 1)
            XCTAssertEqual(app.buttons["stack-menu"].frame.width, 44, accuracy: 1)
            XCTAssertTrue(pinTiles.firstMatch.waitForExistence(timeout: 5))
            back.tap()
        }
        let folders = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", onPhone ? "tabs-folder-" : "sidebar-folder-"))
        XCTAssertTrue(folders.firstMatch.waitForExistence(timeout: 5), "the folder among the pins")
        shot("folder")
        guard onPhone else {
            // The iPad's column has the folder open where it stands, its row
            // under its name and in from it.
            XCTAssertEqual(pinTiles.count, 1)
            XCTAssertGreaterThan(pinTiles.firstMatch.frame.minX, folders.firstMatch.frame.minX + 5)
            // Folded, it goes on showing the tab in front, and no other.
            folders.firstMatch.tap()
            expectation(for: NSPredicate(format: "value CONTAINS 'Folded'"), evaluatedWith: folders.firstMatch)
            waitForExpectations(timeout: 5)
            XCTAssertEqual(pinTiles.count, 1)
            newTab()
            try open("page-two.html", showing: "PAGE-TWO")
            expectation(for: NSPredicate(format: "count == 0"), evaluatedWith: pinTiles)
            waitForExpectations(timeout: 5)
            shot("folder folded")
            folders.firstMatch.tap()
            XCTAssertTrue(pinTiles.firstMatch.waitForExistence(timeout: 5))
            pinTiles.firstMatch.tap()
            expectPage("PAGE-ONE")
            return
        }
        XCTAssertEqual(pinTiles.count, 0, "the pin in its folder, not beside it")
        folders.firstMatch.tap()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        XCTAssertTrue(pinTiles.firstMatch.waitForExistence(timeout: 5))
        shot("folder-opened")
        pinTiles.firstMatch.tap()
        expectPage("PAGE-ONE")
        newTab()
        if app.buttons["cancel"].exists { app.buttons["cancel"].tap() }
        XCTAssertTrue(all("start-pinned").firstMatch.waitForExistence(timeout: 5), "the start page shows the folder with the pins")
        shot("start")
    }

    func testPhoneHistoryClockFollowsHistoryAndThenThePage() throws {
        try XCTSkipUnless(overview, "The phone pushes History over a page")
        try open("header.html", showing: "Light header")
        openMenu("Settings")
        all("settings-appearance").firstMatch.tap()
        all("theme").firstMatch.tap()
        app.buttons["Dark"].firstMatch.tap()
        app.buttons["Done"].firstMatch.tap()
        openMenu("History")
        XCTAssertTrue(all("history-row").firstMatch.waitForExistence(timeout: 5))
        shot("history dark clock")

        // The clock is left of the camera. Sample the ink as well as the
        // background so an all-black status bar can't pass as dark mode.
        let band = CGRect(x: 8, y: 8, width: app.frame.width * 0.3, height: 34)
        let dark = try greySample(XCUIScreen.main.screenshot().image, in: band)
        XCTAssertLessThan(dark.filter { $0 > 120 }.count, dark.count / 2)
        XCTAssertGreaterThan(dark.filter { $0 > 190 }.count, 20)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        expectPage("Light header")
        shot("history back to page")
        let light = try greySample(XCUIScreen.main.screenshot().image, in: band)
        XCTAssertGreaterThan(light.filter { $0 > 120 }.count, light.count / 2)
        XCTAssertGreaterThan(light.filter { $0 < 70 }.count, 20)
    }

    func testHistoryLeavesRoomAroundDates() throws {
        app.terminate()
        app.launchEnvironment["EDEN_HISTORY_DAYS"] = "2"
        app.launch()
        try open("page-one.html", showing: "PAGE-ONE")
        openMenu("History")
        let rows = all("history-row")
        XCTAssertTrue(rows.element(boundBy: 3).waitForExistence(timeout: 5))
        shot("history days")
        let today = rows.element(boundBy: 0).frame
        let days = all("history-day")
        let heading = days.element(boundBy: 1).frame
        let yesterday = rows.element(boundBy: 1).frame
        let next = rows.element(boundBy: 2).frame
        XCTAssertEqual(yesterday.height, today.height, accuracy: 1)
        XCTAssertEqual(next.minY, yesterday.maxY, accuracy: 1)
        // The full date row includes the space above its button.
        XCTAssertGreaterThanOrEqual(heading.height - days.firstMatch.frame.height, 28)
        XCTAssertGreaterThanOrEqual(yesterday.minY - today.maxY, 84)

        days.element(boundBy: 1).tap()
        XCTAssertTrue(rows.element(boundBy: 4).waitForNonExistence(timeout: 5))
        XCTAssertTrue(rows.element(boundBy: 3).exists)
        XCTAssertTrue(rows.firstMatch.label.contains("Page One"))
        shot("history folded")
        days.element(boundBy: 1).tap()
        XCTAssertTrue(rows.element(boundBy: 6).waitForExistence(timeout: 5))
    }

    func testHistoryFilterCalendarAndSelection() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        try open("page-two.html", showing: "PAGE-TWO")
        openMenu("History")
        let visits = all("history-row")
        let row = visits.firstMatch
        XCTAssertTrue(visits.element(boundBy: 1).waitForExistence(timeout: 5))

        // Tap the site under the title, then take the filter off.
        row.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 56, dy: 32)).tap()
        let site = all("history-site").firstMatch
        XCTAssertTrue(site.waitForExistence(timeout: 5))
        shot("history site")
        site.tap()
        XCTAssertTrue(site.waitForNonExistence(timeout: 5))
        let calendar = all("history-calendar").firstMatch
        let compact = calendar.exists
        let today = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Today,'")).firstMatch
        // The second tap on today's date must still reopen the day.
        for attempt in 1...2 {
            all("history-day").firstMatch.tap()
            XCTAssertTrue(row.waitForNonExistence(timeout: 5))
            if compact { calendar.tap() }
            XCTAssertTrue(today.waitForExistence(timeout: 5))
            if attempt == 1 { shot("history calendar") }
            today.tap()
            if compact { XCTAssertTrue(today.waitForNonExistence(timeout: 5)) }
            XCTAssertTrue(row.waitForExistence(timeout: 5))
        }

        all("history-options").firstMatch.tap()
        tapShown("Select")
        let remove = all("history-remove").firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        XCTAssertFalse(remove.isEnabled)
        row.tap()
        XCTAssertTrue(row.isSelected)
        XCTAssertTrue(remove.isEnabled)
        shot("history selected")
        row.tap()
        XCTAssertFalse(remove.isEnabled)
        row.tap()
        remove.tap()
        tapShown("Remove 1")
        XCTAssertTrue(visits.element(boundBy: 1).waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Page One"))
        XCTAssertFalse(row.isSelected)
    }

    private var historySearch: XCUIElement {
        device == "iPhone" ? app.textFields["history-search"] : app.searchFields["Search History"].firstMatch
    }

    func testPhoneHistoryBarSurvivesCancelledBack() throws {
        try XCTSkipUnless(overview, "The phone shares its bar across the stack")
        try open("page-one.html", showing: "PAGE-ONE")
        openMenu("History")
        XCTAssertTrue(historySearch.waitForExistence(timeout: 5))
        XCTAssertTrue(all("history-title").firstMatch.waitForExistence(timeout: 5))
        shot("history before swipe")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.45))
        let end = start.withOffset(CGVector(dx: 48, dy: 8))
        start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(historySearch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.buttons["address"].exists)
        XCTAssertTrue(all("history-title").firstMatch.exists)
        shot("history after cancelled swipe")
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.45)))
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
        XCTAssertFalse(historySearch.exists)
    }

    func testHistoryClearingSearchDropsHiddenSelections() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        openMenu("History")
        let row = all("history-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        all("history-day").firstMatch.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        let sidebar = app.buttons["hide-column"]
        let sidebarOpen = device == "iPad" && sidebar.isHittable
        let search = historySearch
        if device == "iPad", !search.exists {
            app.navigationBars.buttons["Search"].firstMatch.tap()
        }
        XCTAssertTrue(search.waitForExistence(timeout: 5))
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
        try open("page-one.html", showing: "PAGE-ONE")
        try open("page-two.html", showing: "PAGE-TWO")
        openMenu("History")
        let search = historySearch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("page-one\n")
        let row = all("history-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        expectPage("PAGE-ONE")
        all("back").firstMatch.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertEqual(search.value as? String, "page-one")
        row.press(forDuration: 0.8)
        tapShown("Show surrounding pages")
        XCTAssertTrue(saying("Page Two").waitForExistence(timeout: 5))
        shot("history-context")
    }

    func testPadHistoryHeaderWhileScrolling() throws {
        try skipUnlessPad()
        app.terminate()
        app.launchEnvironment["EDEN_HISTORY_DAYS"] = "12"
        app.launch()
        app.typeKey("y", modifierFlags: .command)
        let rows = all("history-row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        app.buttons["hide-column"].tap()
        XCTAssertTrue(app.buttons["show-column"].waitForExistence(timeout: 5))
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(rows.firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.79))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.23))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
        let screen = XCUIScreen.main.screenshot()
        let scrolled = XCTAttachment(screenshot: screen)
        scrolled.name = "history scrolled"
        scrolled.lifetime = .keepAlways
        add(scrolled)
        // Between the short titles and their times, the header and the
        // list should share one background even with visits underneath.
        let title = all("history-title").firstMatch.frame
        let gap = CGRect(x: app.frame.midX, y: title.midY, width: 4, height: 4)
        let header = try XCTUnwrap(greySample(screen.image, in: gap).first)
        let page = try XCTUnwrap(greySample(screen.image, in: gap.offsetBy(dx: 0, dy: 80)).first)
        XCTAssertEqual(Int(header), Int(page), accuracy: 3)
    }

    func testPadHistoryFitsBesideTheSidebarAndAcrossTheWindow() throws {
        try skipUnlessPad()
        try open("page-one.html", showing: "PAGE-ONE")
        try open("page-two.html", showing: "PAGE-TWO")
        app.typeKey("y", modifierFlags: .command)
        let rows = all("history-row")
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 5))
        let tab = all("tab-row").firstMatch
        let first = rows.element(boundBy: 0).frame
        let second = rows.element(boundBy: 1).frame
        let step = second.minY - first.minY
        XCTAssertGreaterThanOrEqual(step, 44)
        XCTAssertLessThanOrEqual(step, tab.frame.height + 8, "Short visits should fit like sidebar tabs")
        // The space between the short title and the time should be the same
        // colour as the page below the list, including in dark mode.
        let screen = XCUIScreen.main.screenshot().image
        let gap = CGRect(x: first.midX, y: first.midY, width: 4, height: 4)
        let below = gap.offsetBy(dx: 0, dy: second.maxY - first.midY + 12)
        let rowGrey = try XCTUnwrap(greySample(screen, in: gap).first)
        let pageGrey = try XCTUnwrap(greySample(screen, in: below).first)
        XCTAssertEqual(Int(rowGrey), Int(pageGrey), accuracy: 3)
        shot("history beside tabs")

        app.buttons["hide-column"].tap()
        XCTAssertTrue(app.buttons["show-column"].waitForExistence(timeout: 5))
        let day = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Today,'")).firstMatch
        if day.exists {
            shot("history tall calendar")
            XCTAssertLessThanOrEqual(day.frame.height, 50)
        }
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(rows.element(boundBy: 1).wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(day.frame.height, 50, "Week rows should stay compact")
        let landscape = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscape.name = "history across window"
        landscape.lifetime = .keepAlways
        add(landscape)
        // Check the same small target in the wider layout, then search
        // straight after jumping to a day while the visit is marked.
        rows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 56, dy: 32)).tap()
        let site = all("history-site").firstMatch
        XCTAssertTrue(site.waitForExistence(timeout: 5))
        site.tap()
        let today = app.buttons.matching(NSPredicate(format: "label == 'Today' AND identifier != 'history-day'")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        today.tap()
        today.tap()
        let search = historySearch
        search.tap()
        search.typeText("page-one\n")
        XCTAssertTrue(rows.element(boundBy: 1).waitForNonExistence(timeout: 5))
        XCTAssertTrue(rows.firstMatch.label.contains("Page One"))
    }

    func testHistoryKeepsPlacesAndForgetsThem() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        openMenu("History")
        let row = all("history-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        shot("history")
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
        app.terminate()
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

    func testTheFieldSuggestsWhereYouHaveBeen() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        app.buttons["address"].tap()
        let field = app.textFields["address-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let clear = app.buttons["Clear"]
        if clear.waitForExistence(timeout: 1) { clear.tap() }
        field.typeText("page-o")
        XCTAssertTrue(all("suggestion").firstMatch.waitForExistence(timeout: 5))
        shot("suggestions")
        // The page visited, its arrow putting it in the field, and typed on
        // from.
        let fill = app.buttons.matching(identifier: "suggestion-fill").firstMatch
        XCTAssertTrue(fill.waitForExistence(timeout: 5), "an arrow to fill in the page")
        // Each row as tall as what it says, not stretched to the room above
        // the keyboard.
        let rows = all("suggestion")
        XCTAssertLessThan(fill.frame.height, 80, "the arrow's row as tall as it says")
        XCTAssertLessThan(field.frame.minY - rows.element(boundBy: 0).frame.minY, CGFloat(rows.count) * 80 + 40,
                          "the card no taller than its rows")
        fill.tap()
        let filled = NSPredicate(format: "value CONTAINS 'page-one'")
        expectation(for: filled, evaluatedWith: field)
        waitForExpectations(timeout: 5)
        field.typeText("?x")
        let typedOn = NSPredicate(format: "value ENDSWITH 'page-one.html?x'")
        expectation(for: typedOn, evaluatedWith: field)
        waitForExpectations(timeout: 5)
        // On iPhone, a tap on the page beneath puts the typing away.
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5), "the typing put away")
    }

    /// A page's own field at its foot raises the keyboard, and the page is
    /// told of it: the field ends up clear of the bar riding the keyboard.
    func testAPagesOwnFieldStaysClearOfTheBar() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "The iPhone's bar")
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
        shot("page field")
    }

    /// The blocker hides an ad slot on a page, and turned off in Settings,
    /// the slot shows again once the page reloads.
    func testTheBlockerHidesAdsUntilTurnedOff() throws {
        // Served over http by scripts/test.sh: the blocker, WebKit's content
        // rules, doesn't apply to a data: page.
        go(try fixture("ad-slot.html"))
        let plain = app.webViews.staticTexts["PLAIN-WORDS"]
        XCTAssertTrue(plain.waitForExistence(timeout: 20), "the page arrived")
        XCTAssertFalse(app.webViews.staticTexts["ADVERT-WORDS"].exists, "the ad slot is hidden")
        shot("blocked")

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

    func testCustomFiltersKeepRulesAndBlockingExceptions() throws {
        let address = try fixture("ad-slot.html")
        let host = try XCTUnwrap(URL(string: address)?.host())
        openMenu("Settings")
        all("settings-privacy").firstMatch.tap()
        all("setting-filters").firstMatch.tap()
        let toggle = app.switches["use-custom-filters"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        let editor = app.textViews["personal-filters"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("##.newsletter")
        app.buttons["save-filters"].firstMatch.tap()
        let count = all("filter-count").firstMatch
        XCTAssertTrue(count.wait(for: \.label, toEqual: "1 rule, 0 skipped", timeout: 10))
        shot("Custom filters")
        app.buttons["Done"].firstMatch.tap()

        go(address)
        expectPage("PLAIN-WORDS")
        let words = app.webViews.staticTexts
        XCTAssertFalse(words["ADVERT-WORDS"].exists)
        XCTAssertFalse(words["NEWSLETTER-WORDS"].exists)
        openMenu("Settings")
        all("settings-privacy").firstMatch.tap()
        all("setting-exceptions").firstMatch.tap()
        let site = app.textFields["exception-site"].firstMatch
        XCTAssertTrue(site.waitForExistence(timeout: 5))
        site.tap()
        site.typeText(host)
        app.buttons["Add exception"].firstMatch.tap()
        app.buttons["Done"].firstMatch.tap()
        app.buttons["reload"].firstMatch.tap()
        expectPage("ADVERT-WORDS")
        expectPage("NEWSLETTER-WORDS")
    }

    /// A page can't send itself to another app; a link tapped in it can,
    /// once you say so.
    func testAnotherAppOpensOnlyFromATappedLinkAndAfterAsking() throws {
        go(try fixture("app-links.html"))
        XCTAssertTrue(app.webViews.staticTexts["APP-LINKS"].waitForExistence(timeout: 20))
        // The page's own redirect, a moment after it loads: no question.
        sleep(2)
        XCTAssertFalse(app.alerts.firstMatch.exists, "a page sending itself away asks nothing")
        app.webViews.links["TEXT-SOMEONE"].tap()
        let ask = app.alerts.firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "a tapped link asks first")
        XCTAssertTrue(ask.staticTexts["This page wants to open another app (sms)."].exists)
        shot("open-app")
        ask.buttons["Cancel"].tap()
        XCTAssertTrue(app.webViews.staticTexts["APP-LINKS"].exists, "and Cancel stays on the page")
    }

    func testDeckEndsWithShortcuts() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        app.terminate()
        let now = Date().timeIntervalSince1970
        app.launchEnvironment["EDEN_DECK_PINS"] = try fixture("")
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(now),"seen":\(now),"front":0,"tabs":[
          {"title":"The winter garden","url":"\(try fixture("garden.html"))"}]}]
        """
        app.launch()
        try open("coast.html", showing: "A day on the coast")
        showTabs()
        let jump = app.buttons["deck-shortcuts"]
        XCTAssertTrue(jump.waitForExistence(timeout: 5))
        shot("Main deck")
        jump.tap()
        let mail = labelled("Mail, pinned")
        XCTAssertTrue(mail.wait(for: \.isHittable, toEqual: true, timeout: 6))
        shot("Shortcut grid")
        func previousCard() {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.55))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: app.frame.width * 0.42, dy: 0)),
                        withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        previousCard()
        let drive = labelled("Drive")
        XCTAssertTrue(drive.wait(for: \.isHittable, toEqual: true, timeout: 5))
        shot("Pinned page")
        previousCard()
        let folder = labelled("Personal Projects")
        XCTAssertTrue(folder.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let menuFrame = app.buttons["tabs-more"].frame
        let doneFrame = app.buttons["tabs-done"].frame
        let folderFrame = folder.frame
        shot("Pinned stack")
        folder.tap()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        XCTAssertTrue(labelled("Field Notes").waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["stack-menu"].frame, menuFrame)
        XCTAssertEqual(app.buttons["tabs-done"].frame, doneFrame)
        XCTAssertFalse(jump.isHittable)
        let page = labelled("Field Notes")
        let from = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 50)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(app.buttons["stack-back"].isHittable)
        shot("Project pages")
        app.buttons["stack-back"].tap()
        XCTAssertTrue(folder.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(folder.frame.midX, folderFrame.midX, accuracy: 1)
        XCTAssertEqual(app.buttons["tabs-more"].frame, menuFrame)
        shot("Projects returned")

        folder.tap()
        XCTAssertTrue(page.wait(for: \.isHittable, toEqual: true, timeout: 5))
        page.tap()
        expectPage("The winter garden")
        showTabs()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        XCTAssertTrue(page.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(page.frame.midX, app.frame.midX, accuracy: 8)
        XCTAssertFalse(drive.isHittable)
        shot("Inside Personal Projects")
        app.buttons["stack-back"].tap()
        XCTAssertTrue(folder.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(folder.frame.midX, app.frame.midX, accuracy: 8)
        jump.tap()
        XCTAssertTrue(mail.wait(for: \.isHittable, toEqual: true, timeout: 5))
        mail.tap()
        expectPage("PAGE-ONE")
        showTabs()
        XCTAssertTrue(mail.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.buttons["stack-back"].isHittable)
        shot("Current shortcut")
        app.buttons["room-private"].tap()
        XCTAssertTrue(app.buttons["empty-new-tab"].waitForExistence(timeout: 5))
        XCTAssertFalse(jump.exists)
        XCTAssertFalse(mail.exists)
        XCTAssertFalse(folder.exists)
        XCTAssertFalse(drive.exists)
        XCTAssertFalse(labelled("MacBook").exists)
    }

    func testDragTabToDevice() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        app.terminate()
        let now = Date().timeIntervalSince1970
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(now),"front":0,"tabs":[
          {"title":"The winter garden","url":"\(try fixture("garden.html"))"}]}]
        """
        app.launch()
        try open("coast.html", showing: "A day on the coast")
        showTabs()
        let mac = labelled("MacBook")
        XCTAssertTrue(mac.waitForExistence(timeout: 5))
        let card = frontCard(behind: 0)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.55, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.4)
        XCTAssertEqual(mac.value as? String, "1 tabs")
        XCTAssertFalse(all("toast").firstMatch.exists)
        XCTAssertTrue(card.exists)
        shot("Device before confirmation")
    }

    func testDragTabToPinnedFolder() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        app.terminate()
        app.launchEnvironment["EDEN_DECK_PINS"] = try fixture("")
        let now = Date().timeIntervalSince1970
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(now),"front":0,"tabs":[
          {"title":"The winter garden","url":"\(try fixture("garden.html"))"}]}]
        """
        app.launch()
        try open("coast.html", showing: "A day on the coast")
        showTabs()
        let folder = labelled("Personal Projects")
        // Keep the device between the source and its folder. Drag across
        // it from the exposed edge without relying on timed auto-scroll.
        let mac = labelled("MacBook")
        XCTAssertTrue(mac.waitForExistence(timeout: 5))
        frontCard(behind: 0).swipeLeft(velocity: .slow)
        XCTAssertEqual(mac.frame.midX, app.frame.midX, accuracy: 8)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.5))
            .press(forDuration: 0.55, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.4)
        expectation(for: NSPredicate(format: "value == '2 tabs'"), evaluatedWith: folder)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(all("tab-card").count, 0)
        XCTAssertEqual(mac.value as? String, "1 tabs")
        folder.tap()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        XCTAssertEqual(pinTiles.count, 2)
        shot("Dropped into folder")
    }

    func testPhoneDeviceActions() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        app.terminate()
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

    func testSwipeRemotePage() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        app.terminate()
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(Date().timeIntervalSince1970),"front":0,"tabs":[
          {"title":"The winter garden","url":"\(try fixture("garden.html"))"},
          {"title":"A day on the coast","url":"\(try fixture("coast.html"))"}]}]
        """
        app.launch()
        showTabs()
        app.buttons["other-devices"].tap()
        labelled("MacBook").tap()
        let page = labelled("The winter garden")
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        page.swipeUp()
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
        XCTAssertTrue(labelled("A day on the coast").isHittable)
    }

    func testSwipeFolderPin() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        app.terminate()
        app.launchEnvironment["EDEN_DECK_PINS"] = try fixture("")
        app.launchEnvironment["EDEN_REMOTE_TABS"] = "[]"
        app.launch()
        showTabs()
        let folder = labelled("Personal Projects")
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        folder.tap()
        let page = labelled("Field Notes")
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        page.swipeUp()
        expectation(for: NSPredicate(format: "value == 'Pinned, closed'"), evaluatedWith: page)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(app.buttons["reopen-tab"].exists)
        page.swipeUp()
        let alert = app.alerts["Delete Pin?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(page.wait(for: \.isHittable, toEqual: true, timeout: 5))
        page.swipeUp()
        alert.buttons["Delete Pin"].tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Empty Folder"].waitForExistence(timeout: 5))
    }

    func testOpenRemoteCopies() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        app.terminate()
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(Date().timeIntervalSince1970),"front":0,"tabs":[
          {"title":"Garden on Mac","url":"\(try fixture("garden.html"))"},
          {"title":"Coast on Mac","url":"\(try fixture("coast.html"))"}]}]
        """
        app.launch()
        try open("garden.html", showing: "The winter garden")
        showTabs()
        let mac = labelled("MacBook")
        mac.tap()
        let menu = app.buttons["stack-menu"]
        XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 5))
        menu.tap()
        labelled("Open All Here").tap()
        let local = all("tab-card")
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: local)
        waitForExpectations(timeout: 5)
        mac.tap()
        let garden = labelled("Garden on Mac")
        XCTAssertTrue(garden.wait(for: \.isHittable, toEqual: true, timeout: 5))
        garden.press(forDuration: 1)
        labelled("Open in New Tab").tap()
        expectPage("The winter garden")
        showTabs()
        XCTAssertEqual(local.count, 3)
    }

    func testImportRemoteGroup() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        app.terminate()
        let group = UUID().uuidString
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(Date().timeIntervalSince1970),"front":0,
          "groups":[{"id":"\(group)","name":"Reading","colour":"sage"}],"tabs":[
          {"group":"\(group)","title":"The winter garden","url":"\(try fixture("garden.html"))"},
          {"group":"\(group)","title":"A day on the coast","url":"\(try fixture("coast.html"))"}]}]
        """
        app.launch()
        showTabs()
        app.buttons["other-devices"].tap()
        labelled("MacBook").tap()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        labelled("Reading").tap()
        XCTAssertTrue(labelled("The winter garden").waitForExistence(timeout: 5))
        let menu = app.buttons["stack-menu"]
        XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 5))
        menu.tap()
        labelled("Open All in Tab Group").tap()
        expectPage("The winter garden")
        showTabs()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        XCTAssertEqual(all("tab-card").count, 2)
        shot("Imported group")
    }

    func testDeviceStackFollowsThePageHeader() throws {
        try XCTSkipUnless(overview, "The phone shows the page behind the clock")
        app.terminate()
        let now = Date().timeIntervalSince1970
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(now),"front":0,"tabs":[
          {"title":"Page header","url":"\(try fixture("header.html"))#top"}]}]
        """
        app.launch()
        try open("header.html", showing: "Light header")

        func cardLightness(_ card: XCUIElement) throws -> UInt8 {
            let screen = XCUIScreen.main.screenshot().image
            let frame = card.frame
            // Below the card's title, where the clock sits on the live page.
            let area = CGRect(x: frame.midX - 40, y: frame.minY + 40, width: 80, height: 10)
            let pixels = area.applying(CGAffineTransform(scaleX: screen.scale, y: screen.scale))
            let sample = try XCTUnwrap(screen.cgImage?.cropping(to: pixels))
            let grey = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                               bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
            grey.interpolationQuality = .high
            grey.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return try XCTUnwrap(grey.data?.assumingMemoryBound(to: UInt8.self).pointee)
        }

        // Warm the MacBook stack with the light copy first. Its URL differs
        // by a fragment, but it should still follow a newer local capture.
        showTabs()
        let mac = labelled("MacBook")
        XCTAssertTrue(mac.waitForExistence(timeout: 5))
        frontCard(behind: 0).swipeLeft(velocity: .slow)
        XCTAssertEqual(mac.frame.midX, app.frame.midX, accuracy: 8)
        XCTAssertGreaterThan(try cardLightness(mac), 150)
        hideTabs()
        newTab()
        try open("header.html#dark", showing: "Dark header")
        showTabs()
        let card = frontCard(behind: 0)
        XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 5))
        shot("Dark tab preview")
        XCTAssertLessThan(try cardLightness(card), 65)
        card.swipeLeft(velocity: .slow)
        XCTAssertEqual(mac.frame.midX, app.frame.midX, accuracy: 8)
        shot("Dark device stack")
        XCTAssertLessThan(try cardLightness(mac), 65)
        mac.tap()
        let preview = all("remote-preview").firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertLessThan(try cardLightness(preview), 65)
        shot("Dark device tab")
        hideTabs()
    }

    func testDeviceStacks() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        app.terminate()
        let now = Date().timeIntervalSince1970 - 120
        let coast = try fixture("coast.html")
        let garden = try fixture("garden.html")
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook Pro","kind":"mac","at":\(now),"seen":\(now),"front":1,"groups":[{"id":"BD267805-57B1-4523-9304-BA5B9B034DF5","name":"Architecture","colour":"sage"}],"tabs":[
          {"group":"BD267805-57B1-4523-9304-BA5B9B034DF5","title":"The winter garden","url":"\(garden)"},
          {"group":"BD267805-57B1-4523-9304-BA5B9B034DF5","title":"A day on the coast","url":"\(coast)","scroll":0.65},
          {"title":"Sunday morning playlist","url":"https://music.apple.com/"},
          {"group":"BD267805-57B1-4523-9304-BA5B9B034DF5","title":"Design systems for teams","url":"https://www.figma.com/"},
          {"title":"Release notes","url":"https://developer.apple.com/documentation/"},
          {"title":"Project roadmap","url":"https://www.notion.so/"}]},
         {"device":"pad","name":"iPad Pro","kind":"ipad","at":\(now),"tabs":[
          {"title":"Designing for reading","url":"https://www.typewolf.com/"},
          {"title":"The making of a garden","url":"https://www.gardenista.com/"}]}]
        """
        app.launch()
        showTabs()
        let devices = app.buttons["other-devices"]
        XCTAssertTrue(devices.waitForExistence(timeout: 5))
        shot("Device entry")
        devices.tap()
        let mac = labelled("MacBook Pro")
        XCTAssertTrue(mac.waitForExistence(timeout: 5))
        shot("Device stack")
        mac.tap()
        let back = app.buttons["stack-back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        let group = labelled("Architecture")
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        shot("Nested group")
        group.tap()
        let page = labelled("A day on the coast")
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertTrue(all("remote-preview").firstMatch.waitForExistence(timeout: 14))
        // No swipe or tap on the second page. Its picture must arrive too.
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: all("remote-preview"))
        waitForExpectations(timeout: 14)
        shot("Remote page")
        page.swipeLeft()
        let fallback = labelled("Design systems for teams")
        XCTAssertTrue(fallback.waitForExistence(timeout: 5))
        shot("Fallback")
        fallback.swipeDown()
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(mac.waitForExistence(timeout: 5))
        hideTabs()
        showTabs()
        shot("Reopened device preview")
        let field = app.textFields["tabs-search"]
        field.tap()
        field.typeText("design")
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: all("remote-card"))
        waitForExpectations(timeout: 5)
        shot("Search stacks")
        let result = labelled("MacBook Pro · Design systems for teams")
        result.press(forDuration: 1)
        labelled("Close Tab on MacBook Pro").tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(result.exists)
    }

    func testAddressSwipesStayOnTheVisibleDeckLevel() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        try open("tall.html", showing: "TOP-TEXT")
        newTab()
        try open("page-one.html", showing: "PAGE-ONE")
        showTabs()
        groupFrontCards()

        // Open a loose tab, then add a page at the end inside the group.
        let stack = all("deck-stack").firstMatch
        XCTAssertTrue(stack.waitForExistence(timeout: 5))
        app.buttons["new-tab"].tap()
        XCTAssertTrue(app.textFields["address-field"].waitForExistence(timeout: 5))
        try open("page-two.html", showing: "PAGE-TWO")
        showTabs()
        app.swipeRight()
        XCTAssertTrue(stack.wait(for: \.isHittable, toEqual: true, timeout: 5))
        stack.tap()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        app.buttons["new-tab"].tap()
        XCTAssertTrue(app.textFields["address-field"].waitForExistence(timeout: 5))
        try open("garden.html", showing: "The winter garden")
        let bar = app.buttons["address"]
        bar.swipeRight()
        expectPage("PAGE-ONE")
        bar.swipeLeft()
        expectPage("The winter garden")

        // In the main deck the group now sits before both loose pages.
        showTabs()
        app.buttons["stack-back"].tap()
        XCTAssertTrue(stack.waitForExistence(timeout: 5))
        app.buttons["new-tab"].tap()
        XCTAssertTrue(app.textFields["address-field"].waitForExistence(timeout: 5))
        try open("coast.html", showing: "A day on the coast")
        bar.swipeRight()
        expectPage("PAGE-TWO")
        bar.swipeLeft()
        expectPage("A day on the coast")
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
        try XCTSkipUnless(overview, "Uses the phone deck")
        try open("coast.html", showing: "A day on the coast")
        newTab()
        try open("garden.html", showing: "The winter garden")
        showTabs()
        groupFrontCards()
        let group = all("deck-stack").firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        XCTAssertEqual(all("tab-card").count, 0)
        shot("Reading stack")
        group.tap()
        XCTAssertTrue(app.buttons["stack-back"].waitForExistence(timeout: 5))
        XCTAssertEqual(all("tab-card").count, 2)
        shot("Reading tabs")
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
        shot("Group before closing")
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

    /// The cross that empties the field is small, and takes a tap a finger's
    /// width round it.
    func testClearTakesATapBesideIt() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        app.buttons["address"].tap()
        let clear = app.buttons["Clear"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(clear.frame.height, 40)
        clear.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 2))
        XCTAssertTrue(app.textFields["address-field"].exists, "still typing")
    }

    /// The cross on a closed tab's toast puts it away, well before its time
    /// is up, wherever in a finger's room round it the tap lands.
    func testTheCrossOnAToastPutsItAway() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        let cross = app.buttons["toast-dismiss"]
        closeFromKeyboard { cross.waitForExistence(timeout: 2) }
        shot("closed, a cross to dismiss")
        XCTAssertGreaterThanOrEqual(cross.frame.width, 44)
        XCTAssertGreaterThanOrEqual(cross.frame.height, 44)
        cross.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.1)).tap()
        XCTAssertTrue(cross.waitForNonExistence(timeout: 1))
        XCTAssertFalse(app.buttons["reopen-tab"].exists)
        expectPage("PAGE-ONE")
    }

    func testKeyboardReopensASecondCopyAfterTheNoticeExpires() throws {
        try XCTSkipUnless(overview, "Uses the phone deck")
        try open("page-one.html", showing: "PAGE-ONE")
        newTab()
        try open("page-one.html", showing: "PAGE-ONE")
        let undo = app.buttons["reopen-tab"]
        closeFromKeyboard { undo.waitForExistence(timeout: 2) }
        XCTAssertTrue(undo.waitForNonExistence(timeout: 9))
        app.typeKey("t", modifierFlags: [.command, .shift])
        expectPage("PAGE-ONE")
        showTabs()
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: all("tab-card"))
        waitForExpectations(timeout: 5)
    }

    func testKeyboardOpensAndClosesATab() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        app.typeKey("t", modifierFlags: .command)
        let field = app.textFields["address-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        closeFromKeyboard { field.waitForNonExistence(timeout: 2) }
        expectPage("PAGE-ONE", timeout: 5)
        app.typeKey("l", modifierFlags: .command)
        XCTAssertTrue(field.waitForExistence(timeout: 5))
    }

    func testKeyboardClosesThePageInFront() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        newTab()
        try open("page-two.html", showing: "PAGE-TWO")
        closeFromKeyboard { app.buttons["reopen-tab"].waitForExistence(timeout: 2) }
        expectPage("PAGE-ONE")
    }

    func testWelcomeDocumentsOpenWithoutLeavingSetup() throws {
        app.terminate()
        app.launchEnvironment["EDEN_WELCOME"] = "1"
        app.launch()
        let next = app.buttons["welcome-next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        for (label, heading) in [("Terms of Use", "Who these terms are between"), ("Privacy Policy", "The short version")] {
            let link = app.links[label]
            XCTAssertTrue(link.waitForExistence(timeout: 3))
            link.tap()
            let title = app.staticTexts[heading]
            XCTAssertTrue(title.waitForExistence(timeout: 4))
            // The accessibility tree can still find white text on a white sheet.
            let ink = try greySample(XCUIScreen.main.screenshot().image, in: title.frame)
            XCTAssertGreaterThan(Int(ink.max() ?? 0) - Int(ink.min() ?? 0), 100)
            shot(label)
            app.buttons["welcome-legal-done"].tap()
            XCTAssertTrue(next.waitForExistence(timeout: 4))
        }
    }

    func testWelcomeCanBeReadAndDismissed() {
        app.terminate()
        app.launchEnvironment["EDEN_WELCOME"] = "1"
        app.launch()
        let next = app.buttons["welcome-next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        shot("welcome")
        next.tap()
        XCTAssertTrue(app.staticTexts["Make Eden yours"].waitForExistence(timeout: 5))
        app.buttons["welcome-dismiss"].tap()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchEnvironment["EDEN_FRESH"] = nil
        app.launch()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
        XCTAssertFalse(next.exists)
    }

    private func greySample(_ image: UIImage, in area: CGRect) throws -> [UInt8] {
        let pixels = area.applying(CGAffineTransform(scaleX: image.scale, y: image.scale))
        let sample = try XCTUnwrap(image.cgImage?.cropping(to: pixels))
        let width = Int(area.width), height = Int(area.height)
        let grey = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                           bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        grey.draw(sample, in: CGRect(origin: .zero, size: area.size))
        let bytes = try XCTUnwrap(grey.data?.assumingMemoryBound(to: UInt8.self))
        return Array(UnsafeBufferPointer(start: bytes, count: width * height))
    }

    func testWelcomeSwipesFollowTheSamePagesAsTheButtons() throws {
        app.terminate()
        app.launchEnvironment["EDEN_WELCOME"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["welcome-next"].waitForExistence(timeout: 8))
        app.swipeLeft(velocity: .slow)
        XCTAssertTrue(app.buttons["welcome-engine"].waitForExistence(timeout: 5))
        // Let go partway through going back. The current page stays put.
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        let partway = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.4))
        middle.press(forDuration: 0.1, thenDragTo: partway, withVelocity: .slow, thenHoldForDuration: 0.25)
        let selector = app.buttons["welcome-engine"]
        XCTAssertTrue(selector.isHittable)
        let original = selector.label
        let position = selector.frame
        let card = all("welcome-settings-card").firstMatch.frame
        selector.tap()
        let menu = all("welcome-engine-menu").firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertEqual(menu.frame.width, card.width, accuracy: 1)
        XCTAssertEqual(menu.frame.midX, card.midX, accuracy: 1)
        XCTAssertLessThan(menu.frame.minY, card.minY)
        // The accessibility frame ends at the last button when all rows
        // fit. Check the visible edge of the paper instead.
        let strip = CGRect(x: card.midX, y: card.maxY - 24, width: 1, height: 24)
        let edge = try greySample(XCUIScreen.main.screenshot().image, in: strip)
        XCTAssertEqual(edge.filter { $0 < 225 }.count, 12, accuracy: 1)
        XCTAssertTrue(app.buttons["Kagi"].exists)
        XCTAssertTrue(app.buttons["Qwant"].isHittable)
        shot("Search menu over setup")
        app.buttons["welcome-engine-back"].tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        XCTAssertEqual(selector.label, original)
        selector.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.24)).tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        XCTAssertEqual(selector.label, original)
        XCTAssertEqual(selector.frame.midY, position.midY, accuracy: 1)
        app.swipeLeft(velocity: .slow)
        XCTAssertTrue(selector.isHittable)
        XCTAssertFalse(menu.exists)
        selector.tap()
        app.buttons["Qwant"].tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        XCTAssertTrue(selector.label.contains("Qwant"))
        XCTAssertEqual(selector.frame.minX, position.minX, accuracy: 1)
        XCTAssertEqual(selector.frame.midY, position.midY, accuracy: 1)
        shot("Engine after selection")
        app.swipeRight(velocity: .slow)
        XCTAssertTrue(app.buttons["welcome-next"].waitForExistence(timeout: 5))
        app.buttons["welcome-next"].tap()
        XCTAssertTrue(selector.label.contains("Qwant"))
        app.buttons["welcome-open"].tap()
        expectPage("Eden on the train")
    }

    func testWelcomeEngineLabelAtXXLarge() throws {
        app.terminate()
        app.launchEnvironment["EDEN_WELCOME"] = "1"
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["welcome-next"].waitForExistence(timeout: 8))
        app.buttons["welcome-next"].tap()
        let card = all("welcome-settings-card").firstMatch
        let menu = all("welcome-engine-menu").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))

        // The button can stay put while its label moves. Measure the ink
        // just after the magnifying glass, above the second line.
        func labelOrigin(_ panel: XCUIElement) throws -> CGPoint {
            let area = CGRect(x: 46, y: 10, width: 94, height: 48)
            let bytes = try greySample(panel.screenshot().image, in: area)
            let ink = bytes.indices.filter { bytes[$0] < 128 }
            let x = try XCTUnwrap(ink.map { $0 % Int(area.width) }.min())
            let y = try XCTUnwrap(ink.first) / Int(area.width)
            return CGPoint(x: x, y: y)
        }

        let start = try labelOrigin(card)
        app.buttons["welcome-engine"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let header = try labelOrigin(menu)
        app.buttons["DuckDuckGo"].tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["welcome-engine"].label.contains("DuckDuckGo"))
        for origin in [header, try labelOrigin(card)] {
            XCTAssertEqual(start.x, origin.x, accuracy: 1)
            XCTAssertEqual(start.y, origin.y, accuracy: 1)
        }
    }

    func testWelcomeWithLargeText() {
        app.terminate()
        app.launchEnvironment["EDEN_WELCOME"] = "1"
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        XCTAssertTrue(app.buttons["welcome-next"].waitForExistence(timeout: 8))
        shot("Welcome intro large text")
        app.buttons["welcome-next"].tap()
        XCTAssertTrue(app.buttons["welcome-engine"].waitForExistence(timeout: 5))
        shot("Welcome large text")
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
            if value == "0" { shot("Welcome sync off large text") }
        }
        app.buttons["welcome-engine"].tap()
        XCTAssertTrue(app.buttons["Kagi"].waitForExistence(timeout: 5))
        shot("Engines large text")
        app.buttons["Kagi"].tap()
        XCTAssertTrue(all("welcome-engine-menu").firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["welcome-engine"].label.contains("Kagi"))
        shot("Selected engine large text")
        app.buttons["welcome-open"].tap()
        expectPage("Eden on the train")
    }

    func testWelcomeOpensTwoLocalPagesAndReplayLeavesThemAlone() throws {
        try XCTSkipUnless(overview, "Uses the phone's address bar")
        app.terminate()
        app.launchEnvironment["EDEN_WELCOME"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["welcome-next"].waitForExistence(timeout: 8))
        app.buttons["welcome-next"].tap()
        app.buttons["welcome-engine"].tap()
        XCTAssertTrue(app.buttons["Kagi"].waitForExistence(timeout: 5))
        shot("Welcome search engines")
        app.buttons["Kagi"].tap()
        XCTAssertTrue(app.buttons["welcome-engine"].label.contains("Kagi"))
        XCTAssertTrue(app.buttons["welcome-open"].waitForExistence(timeout: 5))
        shot("Welcome settings")
        app.buttons["welcome-open"].tap()
        expectPage("Eden on the train")
        shot("Welcome guide")
        app.buttons["address"].swipeLeft()
        expectPage("Tabs that follow you")
        shot("Welcome second guide")
        openMenu("Settings")
        let field = app.textFields["settings-search"]
        field.tap()
        field.typeText("welcome")
        app.buttons["show-welcome"].tap()
        XCTAssertTrue(app.buttons["welcome-next"].waitForExistence(timeout: 5))
        shot("Welcome replay")
        XCTAssertFalse(app.buttons["Close"].exists)
        app.buttons["welcome-next"].tap()
        XCTAssertTrue(app.buttons["welcome-engine"].label.contains("Kagi"))
        app.buttons["welcome-open"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.terminate()
        app.launchEnvironment["EDEN_FRESH"] = nil
        app.launch()
        expectPage("Tabs that follow you")
        showTabs()
        XCTAssertEqual(all("tab-card").count, 2)
    }

    /// The same guides beside a sidebar, turned as the first one says to.
    func testWelcomeGuidesTurnFromTheSidebar() throws {
        try XCTSkipIf(overview, "Uses the sidebar")
        app.terminate()
        app.launchEnvironment["EDEN_WELCOME"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["welcome-next"].waitForExistence(timeout: 8))
        app.buttons["welcome-next"].tap()
        XCTAssertTrue(app.buttons["welcome-open"].waitForExistence(timeout: 5))
        app.buttons["welcome-open"].tap()
        expectPage("Eden on the train")
        shot("Welcome guide beside the sidebar")
        func tapTab(_ title: String) {
            let tab = all("tab-row").matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 5), "\(title) in the sidebar")
            tab.tap()
        }
        tapTab("Tabs that follow you")
        expectPage("Tabs that follow you")
        shot("Welcome second guide beside the sidebar")
        tapTab("Eden on the train")
        expectPage("Eden on the train")
    }

    func testWelcomeOnAnotherDeviceContinuesWithoutSetup() throws {
        app.terminate()
        let now = Date().timeIntervalSince1970
        app.launchEnvironment["EDEN_WELCOME"] = "1"
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(now),"seen":\(now),"front":0,"tabs":[
          {"title":"A page from my Mac","url":"\(try fixture("page-one.html"))","scroll":0.45}]}]
        """
        app.launch()
        XCTAssertTrue(app.staticTexts["Welcome back"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["welcome-next"].exists)
        shot("Welcome back")
        app.buttons["welcome-resume"].tap()
        expectPage("PAGE-ONE")
        showTabs()
        XCTAssertEqual(all("tab-card").count, 1)
    }

    func testThePageMenuChangesAndResetsTextSize() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "The phone tools card")
        try open("page-one.html", showing: "PAGE-ONE")
        showMenu()
        let larger = app.buttons["site-larger"]
        XCTAssertTrue(larger.waitForExistence(timeout: 5))
        larger.tap()
        let size = app.buttons["site-size"]
        XCTAssertEqual(size.label, "110%")
        shot("site-options")
        size.tap()
        XCTAssertEqual(size.label, "100%")
        app.buttons["site-mode"].tap()
        expectPage("PAGE-ONE")
        showMenu()
        XCTAssertTrue(labelled("Request Mobile Site").waitForExistence(timeout: 5))
    }

    func testSettingsOffersTheEngineBlockerAndHandoff() {
        openMenu("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        shot("settings")
        all("settings-general").firstMatch.tap()
        XCTAssertTrue(app.switches["handoff"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.switches["handoff"].value as? String, "0")
        shot("General")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        all("settings-privacy").firstMatch.tap()
        XCTAssertTrue(app.switches["blocks"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.switches["blocks"].value as? String, "1")
        shot("Privacy")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        all("settings-browsing").firstMatch.tap()
        XCTAssertTrue(all("setting-engine").firstMatch.waitForExistence(timeout: 4))
        shot("Browsing")
        all("setting-engine").firstMatch.tap()
        XCTAssertTrue(app.buttons["DuckDuckGo"].waitForExistence(timeout: 4))
        app.buttons["DuckDuckGo"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(labelled("DuckDuckGo").waitForExistence(timeout: 4))
    }

    /// Settings' rows, and the pages they open, name the device they are on.
    func testSettingsNamesTheDevice() {
        let folder = "On My \(device) › Eden › Downloads"
        openMenu("Settings")
        for (section, setting, row, page) in [
            ("general", "downloads", folder, folder),
            ("privacy", "filters", "lists on this \(device).", "stay on this \(device)."),
            ("privacy", "history", "Clear history", "closures on this \(device)."),
            ("about", "privacy", "Installed on this \(device).", "On this \(device)")
        ] {
            all("settings-" + section).firstMatch.tap()
            XCTAssertTrue(saying(row).waitForExistence(timeout: 5), row)
            XCTAssertFalse(saying(otherDevice).exists, section)
            shot(section)
            all("setting-" + setting).firstMatch.tap()
            XCTAssertTrue(saying(page).waitForExistence(timeout: 5), page)
            XCTAssertFalse(saying(otherDevice).exists, setting)
            shot(setting)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
    }

    func testLockedPrivateTabsCoverThePageOnReturn() throws {
        openMenu("Settings")
        all("settings-tabs").firstMatch.tap()
        let toggle = app.switches["lock"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        shot("Tabs")
        app.buttons["Done"].firstMatch.tap()
        newPrivateTab()
        XCTAssertTrue(all("private-note").firstMatch.waitForExistence(timeout: 5))
        try open("page-one.html", showing: "PAGE-ONE")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.buttons["Unlock"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.webViews.staticTexts["PAGE-ONE"].exists)
        shot("Private lock")
        app.buttons["Close All Private Tabs"].tap()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.webViews.staticTexts["PAGE-ONE"].exists)
    }

    func testDarkWebsitesMatchesTheStatusBarToThePage() throws {
        try XCTSkipUnless(overview, "The phone shows the page behind the clock")
        app.terminate()
        let now = Date().timeIntervalSince1970
        app.launchEnvironment["EDEN_REMOTE_TABS"] = """
        [{"device":"mac","name":"MacBook","kind":"mac","at":\(now),"front":0,"tabs":[
          {"title":"Tall","url":"\(try fixture("tall.html"))#top"}]}]
        """
        app.launch()
        try open("tall.html", showing: "TOP-TEXT")

        func toggleDarkPages() {
            openMenu("Settings")
            all("settings-appearance").firstMatch.tap()
            let toggle = app.switches["darkPages"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            toggle.tap()
            app.buttons["Done"].firstMatch.tap()
            XCTAssertTrue(app.buttons["address"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        }

        // Compare the clock band, page and blur under the toolbar.
        // Average each strip to allow for text on the white fixture.
        func check(dark: Bool) {
            let matches = NSPredicate { _, _ in
                guard let image = XCUIScreen.main.screenshot().image.cgImage,
                      let canvas = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                             bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0),
                      let pixel = canvas.data?.assumingMemoryBound(to: UInt8.self) else { return false }
                canvas.interpolationQuality = .high
                let height = CGFloat(image.height)
                return [0.02, 0.12, 0.97].allSatisfy { y in
                    let rect = CGRect(x: 0, y: height * y, width: CGFloat(image.width), height: height * 0.02)
                    guard let strip = image.cropping(to: rect) else { return false }
                    canvas.draw(strip, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                    return dark ? pixel[0] < 65 : pixel[0] > 150
                }
            }
            expectation(for: matches, evaluatedWith: app)
            waitForExpectations(timeout: 5)
        }

        func cardLightness(_ card: XCUIElement) throws -> UInt8 {
            let screen = XCUIScreen.main.screenshot().image
            let frame = card.frame
            // Below the card's title, where the clock sits on the live page.
            let area = CGRect(x: frame.midX - 40, y: frame.minY + 40, width: 80, height: 10)
            let pixels = area.applying(CGAffineTransform(scaleX: screen.scale, y: screen.scale))
            let sample = try XCTUnwrap(screen.cgImage?.cropping(to: pixels))
            let grey = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                               bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
            grey.interpolationQuality = .high
            grey.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return try XCTUnwrap(grey.data?.assumingMemoryBound(to: UInt8.self).pointee)
        }

        // Warm the MacBook stack with the light copy first. Its URL differs
        // by a fragment, but it should still follow a newer local capture.
        showTabs()
        let mac = labelled("MacBook")
        XCTAssertTrue(mac.waitForExistence(timeout: 5))
        frontCard(behind: 0).swipeLeft(velocity: .slow)
        XCTAssertEqual(mac.frame.midX, app.frame.midX, accuracy: 8)
        XCTAssertGreaterThan(try cardLightness(mac), 150)
        hideTabs()
        toggleDarkPages()
        check(dark: true)
        shot("Dark website")
        showTabs()
        let card = frontCard(behind: 0)
        XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 5))
        shot("Dark tab preview")
        XCTAssertLessThan(try cardLightness(card), 65)
        card.swipeLeft(velocity: .slow)
        XCTAssertEqual(mac.frame.midX, app.frame.midX, accuracy: 8)
        shot("Dark device stack")
        XCTAssertLessThan(try cardLightness(mac), 65)
        mac.tap()
        let preview = all("remote-preview").firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertLessThan(try cardLightness(preview), 65)
        shot("Dark device tab")
        hideTabs()
        app.webViews.firstMatch.swipeUp()
        let tucked = app.buttons["address-tucked"]
        XCTAssertTrue(tucked.waitForExistence(timeout: 5))
        check(dark: true)
        tucked.tap()
        toggleDarkPages()
        check(dark: false)
        shot("Restored website")
    }

    func testSettingsAppearanceAndDataControls() throws {
        try open("page-one.html", showing: "PAGE-ONE")
        openMenu("Settings")
        all("settings-appearance").firstMatch.tap()
        let picker = all("theme").firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 4))
        picker.tap()
        app.buttons["Dark"].firstMatch.tap()
        XCTAssertTrue(app.switches["darkPages"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(all("settings-privacy").firstMatch.waitForExistence(timeout: 4))
        shot("Dark Settings")
        all("settings-privacy").firstMatch.tap()
        let data = all("setting-data").firstMatch
        XCTAssertTrue(data.waitForExistence(timeout: 4))
        shot("Dark Privacy")
        data.tap()
        XCTAssertTrue(app.navigationBars["Website data"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        all("setting-history").firstMatch.tap()
        XCTAssertTrue(app.buttons["Last hour"].waitForExistence(timeout: 4))
        app.buttons["Last hour"].tap()
        let erase = app.buttons["Clear Last hour"]
        XCTAssertTrue(erase.waitForExistence(timeout: 4))
        // The compact confirmation is a popover. Tapping outside cancels.
        let outside = app.otherElements["PopoverDismissRegion"]
        if outside.exists {
            outside.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        } else {
            app.buttons["Cancel"].firstMatch.tap()
        }
        XCTAssertTrue(erase.waitForNonExistence(timeout: 4))
        app.buttons["Done"].firstMatch.tap()
        openMenu("History")
        XCTAssertTrue(all("history-row").firstMatch.waitForExistence(timeout: 5))
    }

    func testSearchChangesTheSameSettingAsAppearance() {
        openMenu("Settings")
        let field = app.textFields["settings-search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("reload")
        let toggle = app.switches["reload"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 4))
        shot("Setting search")
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        app.buttons["Clear search"].tap()
        all("settings-appearance").firstMatch.tap()
        XCTAssertTrue(app.switches["collapse"].waitForExistence(timeout: 4))
        XCTAssertEqual(toggle.value as? String, "0")
        shot("Appearance")
        app.buttons["Done"].firstMatch.tap()
        openMenu("Settings")
        all("settings-appearance").firstMatch.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 4))
        XCTAssertEqual(toggle.value as? String, "0")
    }
}
