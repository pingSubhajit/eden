import WebKit
import XCTest
@testable import Eden

// A page the window lets load stays in Eden, never handed by WebKit to an
// app that claims its site, such as a web app added to the Dock.
final class StayInEdenTests: XCTestCase {
    func testAllowNeverTriesTheSitesApp() {
        // WebKit's _WKNavigationActionPolicyAllowWithoutTryingAppLink.
        XCTAssertEqual(Browser.staying(.allow).rawValue, 3)
        XCTAssertEqual(WKNavigationActionPolicy.download.rawValue, 2, "the one it follows")
    }

    func testEveryOtherAnswerIsPassedOn() {
        XCTAssertEqual(Browser.staying(.cancel), .cancel)
        XCTAssertEqual(Browser.staying(.download), .download)
    }
}
