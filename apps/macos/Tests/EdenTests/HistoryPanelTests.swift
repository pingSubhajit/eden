import EdenCore
import XCTest
@testable import Eden

@MainActor
final class HistoryPanelTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "history-panel-\(getpid())", 1)
        super.setUp()
    }

    func testReturnFromSurroundingPagesRestoresDeviceSearchAndCalendar() throws {
        let history = History(file: "panel-\(UUID()).json", read: { _ in nil })
        defer { history.retire() }
        let url = try XCTUnwrap(URL(string: "https://example.org/page"))
        history.record(url, title: "Read", origin: .init(id: "pad", kind: .ipad))
        let visit = try XCTUnwrap(history.timeline().first?.id)
        let day = Calendar.current.startOfDay(for: visit.date)
        let place = HistoryPlace()
        place.folded = [day]
        let filter = HistoryFilter(query: "read", site: "example.org", device: "pad", range: day...day)
        place.filter = filter
        let other = day.addingTimeInterval(-86400)
        place.folded = [other]
        place.month = other
        place.selectedDay = other
        place.surround(visit)
        XCTAssertEqual(place.filter, HistoryFilter())
        XCTAssertFalse(place.folded.contains(day))
        XCTAssertEqual(place.selectedDay, day)
        place.restore()
        XCTAssertEqual(place.filter, filter)
        XCTAssertEqual(place.anchor, visit)
        XCTAssertEqual(place.folded, [other])
        XCTAssertEqual(place.month, other)
        XCTAssertEqual(place.selectedDay, other)
        XCTAssertNil(place.previous)
    }
}
