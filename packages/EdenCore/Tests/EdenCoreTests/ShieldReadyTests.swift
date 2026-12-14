import Foundation
import WebKit
import XCTest
@testable import EdenCore

/// The first pages after launch wait for the blocker's list (Shield.whenReady):
/// a load asked for while it is being prepared goes once it is ready, and
/// after that, and with nothing being prepared, at once.
@MainActor
final class ShieldReadyTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shield-ready-\(UUID().uuidString)")

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testALoadWaitsForTheListThenNothingWaits() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let shield = Shield(store: WKContentRuleListStore(url: folder))
        var ran: [Bool] = []
        shield.compile()
        shield.whenReady { ran.append(shield.list != nil) }
        XCTAssertTrue(ran.isEmpty, "held while the list is prepared")
        let deadline = Date().addingTimeInterval(10)
        while ran.isEmpty, Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(ran, [true], "let go once the list is ready, and only once")
        shield.whenReady { ran.append(true) }
        XCTAssertEqual(ran.count, 2, "after that, at once")
    }

    func testNothingWaitsWithNothingBeingPrepared() {
        let shield = Shield(store: nil)
        var ran = false
        shield.whenReady { ran = true }
        XCTAssertTrue(ran, "not prepared yet: at once")
        shield.compile()
        var after = false
        shield.whenReady { after = true }
        XCTAssertTrue(after, "nowhere to compile it: at once")
        XCTAssertNotNil(shield.trouble)
    }

    func testNothingWaitsWithTheBlockerOff() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let shield = Shield(store: WKContentRuleListStore(url: folder))
        shield.enabled = false
        shield.compile()
        var ran = false
        shield.whenReady { ran = true }
        XCTAssertTrue(ran)
    }
}
