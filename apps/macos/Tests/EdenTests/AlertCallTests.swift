import XCTest
@testable import Eden

/// An alert from a page sharing its WebKit process with a call is answered at
/// once, so the call goes on (a meeting joined from a calendar froze at the
/// calendar's reminder). Every other alert waits for its answer as before.
final class AlertCallTests: XCTestCase {
    func testAlertInACallsProcessIsAnsweredAtOnce() {
        XCTAssertTrue(Dialogs.stopsCall(process: 4012, calls: [3990, 4012]))
    }

    func testAlertInAnotherProcessWaits() {
        XCTAssertFalse(Dialogs.stopsCall(process: 4012, calls: [3990]))
    }

    func testAlertWithNoCallWaits() {
        XCTAssertFalse(Dialogs.stopsCall(process: 4012, calls: []))
    }

    func testPageWithNoProcessWaits() {
        XCTAssertFalse(Dialogs.stopsCall(process: nil, calls: [3990]))
    }
}
