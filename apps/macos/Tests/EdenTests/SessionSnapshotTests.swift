import AppKit
import EdenCore
import XCTest
@testable import Eden

@MainActor
final class SessionSnapshotTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "session-snapshot-\(getpid())", 1)
        super.setUp()
    }

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        CleanWorld.reset()
        let browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        addTeardownBlock { @MainActor in browser.closeAll() }
        return browser
    }

    private func page(_ title: String, group: TabGroup? = nil, privatePage: Bool = false) throws -> Tab {
        let tab = Tab(shy: privatePage)
        tab.restore(url: try XCTUnwrap(URL(string: "https://example.org/\(title)")), title: title)
        tab.groupID = group?.id
        return tab
    }

    func testOnlySavedPagesKeepGroupsInTheirOriginalOrder() throws {
        let browser = makeBrowser()
        let space = UUID()
        let groups = (0..<128).map { TabGroup(id: UUID(), name: "g\($0)", collapsed: $0.isMultiple(of: 2)) }
        let hidden = TabGroup(id: UUID(), name: "Private", collapsed: false)
        let empty = TabGroup(id: UUID(), name: "Blank", collapsed: false)
        let privateTab = try page("private", group: hidden, privatePage: true)
        let blank = Tab()
        blank.groupID = empty.id
        // The order of the tabs needn't match the order of the groups.
        let pages = try groups.reversed().map { try page($0.name, group: $0) }
        browser.parked[space] = Parked(tabs: [privateTab, blank] + pages, active: pages.last?.id,
                                       groups: [hidden] + groups + [empty])

        let saved = try XCTUnwrap(browser.allRows()[space.uuidString])
        XCTAssertEqual(saved.groups, groups)
        XCTAssertEqual(saved.tabs.map(\.title), pages.map(\.title))
        XCTAssertEqual(saved.tabs.map(\.groupID), pages.map(\.groupID))
        XCTAssertEqual(saved.active, pages.count - 1)
    }

    func testOnlyVisiblePanesAreTouchedAndTheSplitRestores() throws {
        let browser = makeBrowser()
        let previous = browser.prefs.splitView
        defer { browser.prefs.splitView = previous }
        browser.prefs.splitView = true
        let group = TabGroup(id: UUID(), name: "Pair", collapsed: false)
        let left = try page("left", group: group), right = try page("right", group: group)
        let other = try page("other")
        let split = TabSplit(tabs: [left.id, right.id], axis: .vertical, sizes: [0.25, 0.75], focused: right.id)
        browser.tabGroups = [group]
        browser.showRow([other, left, right], active: right.id, splits: [split])
        let space = UUID(), parked = try page("parked")
        browser.parked[space] = Parked(tabs: [parked], active: parked.id)
        let old = Date(timeIntervalSinceReferenceDate: 1234)
        for tab in [left, right, other, parked] { tab.touch(at: old) }

        let start = Date()
        let rows = browser.allRows()
        let saved = try XCTUnwrap(rows[browser.spaceID.uuidString])
        XCTAssertEqual(saved.tabs.map(\.title), ["other", "left", "right"])
        XCTAssertEqual(saved.tabs.first?.touched, old)
        for entry in saved.tabs.dropFirst() {
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(entry.touched), start)
        }
        XCTAssertEqual(saved.active, 2)
        XCTAssertEqual(saved.splits.first?.tabs, [1, 2])
        let background = try XCTUnwrap(rows[space.uuidString])
        XCTAssertEqual(background.tabs.first?.touched, old)
        XCTAssertNil(background.groups)
        browser.parked[space]?.groups = []
        XCTAssertEqual(browser.allRows()[space.uuidString]?.groups, [])

        browser.record.rows = rows
        let restored = browser.loadRow(browser.spaceID)
        defer { restored.tabs.forEach { $0.close() } }
        XCTAssertEqual(restored.tabs.map(\.address), [other.address, left.address, right.address])
        XCTAssertEqual(restored.groups, [group])
        XCTAssertEqual(restored.tabs.map(\.groupID), [nil, group.id, group.id])
        XCTAssertEqual(restored.active, restored.tabs.last?.id)
        let pair = try XCTUnwrap(restored.splits.first)
        XCTAssertEqual(pair.tabs, restored.tabs.dropFirst().map(\.id))
        XCTAssertEqual(pair.focused, restored.active)
        XCTAssertEqual(pair.axis, split.axis)
        XCTAssertEqual(pair.sizes, split.sizes)
    }
}
