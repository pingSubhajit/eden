import AppKit
import WebKit
import XCTest
@testable import Eden

/// A tab brought back from the last session has its store at once and the
/// rest of its configuration only with its page.
@MainActor
final class TabConfigurationLaterTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "tab-configuration-later-\(getpid())", 1)
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
    }

    func testItsPageIsMadeInItsSpacesStore() {
        let space = Spaces.current
        let tab = Tab(space: space)
        XCTAssertTrue(tab.store === Spaces.store(for: space))
        XCTAssertNil(tab.built)
        XCTAssertTrue(tab.web.configuration.websiteDataStore === tab.store)
        tab.close()
    }

    func testOneThatHasAConfigurationKeepsItsStore() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(configuration: configuration)
        XCTAssertTrue(tab.store === configuration.websiteDataStore)
        XCTAssertTrue(tab.web.configuration.websiteDataStore === configuration.websiteDataStore)
        tab.close()
    }

    /// What four hundred tabs brought back cost to make, each way: told,
    /// not checked, since a machine's speed varies.
    func testFourHundredTabsBroughtBack() {
        let space = Spaces.current
        func time(_ make: () -> Tab) -> Double {
            var tabs: [Tab] = []
            let start = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<400 { tabs.append(make()) }
            let took = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            XCTAssertEqual(tabs.count, 400)
            return took
        }
        _ = time { Tab(space: space) }
        let before = time { Tab(configuration: Web.configuration(space: space)) }
        let after = time { Tab(space: space) }
        print(String(format: "400 tabs brought back: %.1f ms with a configuration each, %.1f ms without", before, after))
    }
}
