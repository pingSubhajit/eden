import AppKit
import EdenPluginAPI
import WebKit
import XCTest
@testable import Eden

final class DevToolsPackageTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "devtools-packages-\(getpid())", 1)
        super.setUp()
    }

    private func settings() throws -> UserDefaults {
        let suite = "com.subhajit.eden.beta.test.devtools.\(UUID().uuidString)"
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { store.removePersistentDomain(forName: suite) }
        return store
    }

    func testFullIsTheDefaultOnlyWhenBundled() throws {
        let store = try settings()
        let choice = DevToolsChoice(settings: store, available: [.lite, .full])
        XCTAssertEqual(choice.installed, [.full])
        XCTAssertEqual(choice.primary, .full)
        XCTAssertTrue(choice.useFull)
        XCTAssertNil(store.object(forKey: "devtools.installed"))
        XCTAssertNil(DevToolsChoice(settings: store, available: [.lite]).primary)
        XCTAssertFalse(DevToolsChoice(settings: store, available: []).useFull)
    }

    func testSavedInspectorAndRemovalSurviveRelaunch() throws {
        let store = try settings()
        let available = Set(DevToolsPackage.allCases)
        var choice = DevToolsChoice(settings: store, available: available)
        choice.inspectWithFull(false)
        choice.save(to: store)
        choice = DevToolsChoice(settings: store, available: available)
        XCTAssertEqual(choice.primary, .full)
        XCTAssertFalse(choice.useFull)
        choice.inspectWithFull(true)
        choice.save(to: store)
        XCTAssertTrue(DevToolsChoice(settings: store, available: available).useFull)
        choice.remove(.full)
        choice.save(to: store)
        choice = DevToolsChoice(settings: store, available: available)
        XCTAssertTrue(choice.installed.isEmpty)
        XCTAssertNil(choice.primary)
        XCTAssertFalse(choice.useFull)
    }

    func testSwitchAndRemovalReturnKeysToWebInspector() throws {
        let store = try settings()
        var choice = DevToolsChoice(settings: store, available: [.lite, .full])
        choice.remove(.full)
        choice.install(.lite)
        choice.save(to: store)
        choice = DevToolsChoice(settings: store, available: [.lite, .full])
        choice.select(.full)
        choice.inspectWithFull(true)
        XCTAssertEqual(choice.primary, .lite)
        XCTAssertFalse(choice.useFull)
        choice.install(.full)
        choice.inspectWithFull(true)
        choice.select(.lite)
        XCTAssertFalse(choice.useFull)
        choice.select(.full)
        XCTAssertFalse(choice.useFull)
        choice.inspectWithFull(true)
        choice.remove(.full)
        XCTAssertEqual(choice.primary, .lite)
        XCTAssertFalse(choice.useFull)
        choice.remove(.lite)
        XCTAssertNil(choice.primary)
    }

    @MainActor
    func testPrivateTabsAlwaysUseWebInspector() throws {
        _ = NSApplication.shared
        let url = try XCTUnwrap(URL(string: "https://example.test/private?value=1"))
        var choice = DevToolsChoice(settings: try settings(), available: [.full])
        for (shy, persistent) in [(true, false), (true, true), (false, false), (false, true)] {
            let configuration = WKWebViewConfiguration()
            if !persistent { configuration.websiteDataStore = .nonPersistent() }
            let tab = Tab(shy: shy, configuration: configuration)
            defer { tab.close() }
            tab.setAddressOptimistically(url)
            XCTAssertNil(DevToolsPackages.eligiblePage(tab))
            XCTAssertEqual(choice.inspector(for: tab), .web)
            XCTAssertNil(tab.built, "Looking up the label must not wake a page")
            let web = tab.web
            if !shy && persistent {
                XCTAssertTrue(DevToolsPackages.eligiblePage(tab) === web)
                XCTAssertEqual(choice.inspector(for: tab), .full)
                choice.inspectWithFull(false)
                XCTAssertEqual(choice.inspector(for: tab), .web)
                choice.inspectWithFull(true)
                XCTAssertEqual(choice.inspector(for: tab), .full)
            } else {
                XCTAssertNil(DevToolsPackages.eligiblePage(tab))
                XCTAssertEqual(choice.inspector(for: tab), .web)
            }
        }
    }

    @MainActor
    func testShortcutNameUsesTheSavedChoiceEvenWithoutAnInspectablePage() throws {
        let shortcut = try XCTUnwrap(Command.named("view.inspector"))
        var choice = DevToolsChoice(settings: try settings(), available: [.full])
        XCTAssertEqual(choice.inspector(for: nil), .web)
        XCTAssertEqual(shortcut.title(for: choice.defaultInspector), "Developer Tools")
        choice.inspectWithFull(false)
        XCTAssertEqual(shortcut.title(for: choice.defaultInspector), "Web Inspector")
    }

    @MainActor
    func testInspectorNamesFindTheSameCommandOnAPrivatePage() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.newShyTab()
        let command = AddressCommand.menu("view.inspector")
        XCTAssertFalse(command.available(in: browser))
        let tab = try XCTUnwrap(browser.active)
        tab.setAddressOptimistically(try XCTUnwrap(URL(string: "https://example.test/")))
        for word in ["web inspector", "developer tools", "devtools"] {
            let offers = browser.placeOffers(for: word).offers
            let row = try XCTUnwrap(offers.first { $0.command == command }, word)
            XCTAssertEqual(row.key, "Web Inspector")
        }
    }

    @MainActor
    func testRemovalDefersWebInspectorOnlyOnPagesStillDisconnecting() {
        _ = NSApplication.shared
        let handoff = DevToolsHandoff()
        let page = WKWebView(frame: .zero)
        let other = WKWebView(frame: .zero)
        var finish: (@MainActor () -> Void)?
        handoff.wait(for: page) { finish = $0 }
        handoff.wait(for: other) { $0() }
        var opened: [String] = []
        handoff.whenReleased(page) { opened.append("inspector") }
        handoff.whenReleased(page) { opened.append("console") }
        handoff.whenReleased(other) { opened.append("other") }
        XCTAssertEqual(opened, ["other"])
        finish?()
        handoff.whenReleased(page) { opened.append("element") }
        XCTAssertEqual(opened, ["other", "inspector", "console", "element"])
    }

    func testSettingsCannotSupplyAnotherPackageOrPath() throws {
        let store = try settings()
        store.set(["../full", "file:///tmp/Tools.bundle", "lite"], forKey: "devtools.installed")
        store.set("../full", forKey: "devtools.primary")
        store.set(true, forKey: "devtools.inspectWithFull")
        let choice = DevToolsChoice(settings: store, available: Set(DevToolsPackage.allCases))
        XCTAssertEqual(choice.installed, [.lite])
        XCTAssertEqual(choice.primary, .lite)
        XCTAssertFalse(choice.useFull)
    }

    func testSignedMetadataRequiresTheExactPackageAndAPI() {
        for package in DevToolsPackage.allCases {
            let info: [String: Any] = [
                "CFBundleIdentifier": "com.subhajit.eden.beta.devtools.\(package.id)",
                "CFBundleExecutable": package.product,
                "CFBundlePackageType": "BNDL",
                "NSPrincipalClass": package.principal,
                EdenDevToolsAPI.infoKey: EdenDevToolsAPI.version,
            ]
            XCTAssertTrue(package.matches(info))
            for key in info.keys {
                var wrong = info
                wrong[key] = key == EdenDevToolsAPI.infoKey ? 99 as Any : "../other"
                XCTAssertFalse(package.matches(wrong), key)
            }
            // The unit test host is not a signed copy of Eden. It never
            // gets an ad-hoc exception to run code.
            XCTAssertThrowsError(try package.verifiedBundle())
        }
    }

    func testRequestsStayOnTheWebAndStripCredentialsOnRedirect() throws {
        for address in ["file:///tmp/item", "data:text/plain,test", "javascript:void(0)", "https://user@example.test/"] {
            let url = try XCTUnwrap(URL(string: address))
            XCTAssertNil(DevToolsRedirects.follow(URLRequest(url: url)))
        }
        let url = try XCTUnwrap(URL(string: "https://example.test/site.map"))
        var request = URLRequest(url: url)
        request.setValue("test", forHTTPHeaderField: "Authorization")
        request.setValue("test", forHTTPHeaderField: "Cookie")
        let redirected = try XCTUnwrap(DevToolsRedirects.follow(request))
        XCTAssertNil(redirected.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(redirected.value(forHTTPHeaderField: "Cookie"))
        XCTAssertEqual(redirected.url, url)
    }

    @MainActor
    func testSettingsListBothEditionsUnderDeveloper() throws {
        let item = try XCTUnwrap(SettingsIndex.items(in: "developer").first { $0.id == "devtools" })
        XCTAssertEqual(item.page, .about)
        for text in ["Developer Tools Lite", "Full", "recorder", "web inspector", "lighthouse"] {
            XCTAssertTrue(SettingsIndex.find(text).contains { $0.id == item.id }, text)
        }
    }
}
