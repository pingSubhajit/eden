import EdenCore
import XCTest
@testable import Eden

/// Keep the device lists from before the drag. An unchanged list alone
/// can't tell a queued send from a rejected drop, so read the request
/// the Mac would upload too.
@MainActor
struct PhoneDrop {
    private let before = Sync.shared.elsewhere

    static var requests: [String: String] {
        AppScope(sync: Sync.shared).snapshot(agreed: [:]).filter { SyncItems.isAsk($0.key) }
    }

    func check(_ tab: Eden.Tab, in browser: Browser, url: String, title: String,
               file: StaticString = #filePath, line: UInt = #line) throws {
        let items = Self.requests
        let opens = SyncItems.openAsks(items, on: "phone", now: Date().timeIntervalSince1970)
        XCTAssertEqual(items.count, 1, file: file, line: line)
        let ask = try XCTUnwrap(opens.values.first, file: file, line: line)
        XCTAssertEqual(ask.page.url, url, file: file, line: line)
        XCTAssertEqual(ask.page.title, title, file: file, line: line)
        XCTAssertEqual(ask.page.tabID, tab.id, file: file, line: line)
        XCTAssertEqual(ask.page.space, browser.spaceID, file: file, line: line)
        XCTAssertEqual(ask.seen, before.first { $0.device == "phone" }?.at, file: file, line: line)
        XCTAssertEqual(Sync.shared.pendingOpens, ["phone": [url]], file: file, line: line)
        XCTAssertEqual(Sync.shared.elsewhere, before, file: file, line: line)
    }
}
