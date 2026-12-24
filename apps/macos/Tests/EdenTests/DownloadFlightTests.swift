import EdenCore
import XCTest
@testable import Eden

@MainActor
final class DownloadFlightTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "download-flight-\(getpid())", 1)
        super.setUp()
    }

    func testFinishedFlightKeepsProgressThroughASidebarPeek() {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.folded = true
        browser.downloadsEdge = true
        XCTAssertNil(browser.flight)
        let edge = browser.downloadEdge
        XCTAssertNotNil(edge)
        browser.peeking = true
        XCTAssertNil(browser.downloadEdge)
        browser.peeking = false
        XCTAssertEqual(browser.downloadEdge, edge)
        browser.downloadsEdge = false
        XCTAssertNil(browser.downloadEdge)
    }

    private let click = CGPoint(x: 600, y: 300)
    /// The downloads button at the column's foot.
    private let foot = CGPoint(x: 80, y: 760)

    func testOnlyTheFirstNewDownloadUsesARecentClick() {
        var press: DownloadFlight.Press? = .init(at: click, time: 5)
        XCTAssertEqual(DownloadFlight.take(&press, now: 5.1, enabled: true, reduced: false), click)
        XCTAssertNil(DownloadFlight.take(&press, now: 5.2, enabled: true, reduced: false))
        press = .init(at: click, time: 5)
        XCTAssertNil(DownloadFlight.take(&press, now: 5 + DownloadFlight.pressAge, enabled: true, reduced: false))
        XCTAssertNil(press)
    }

    func testBothReduceMotionSwitchesAndAnOptOutSkipTheFlight() {
        let instant = Motion.instant
        let reduced = Motion.testReduceMotion
        defer {
            Motion.instant = instant
            Motion.testReduceMotion = reduced
        }
        for (system, eden, enabled) in [(true, false, true), (false, true, true), (false, false, false)] {
            Motion.testReduceMotion = system
            Motion.instant = eden
            var press: DownloadFlight.Press? = .init(at: click, time: 5)
            XCTAssertNil(DownloadFlight.take(&press, now: 5.1, enabled: enabled, reduced: Motion.reduced))
            XCTAssertNil(press)
        }
        XCTAssertLessThan(DownloadFlight.duration(light: true), DownloadFlight.duration(light: false))
    }

    func testOffByDefaultFindableAndPersisted() throws {
        let key = DownloadFlight.settingKey
        let saved = Store.settings.object(forKey: key)
        defer { Store.settings.set(saved, forKey: key) }
        Store.settings.removeObject(forKey: key)
        let prefs = Preferences()
        XCTAssertFalse(prefs.animatesDownloads)
        XCTAssertNil(Store.settings.object(forKey: key))
        let toggle = try XCTUnwrap(SettingsIndex.item(key))
        XCTAssertEqual(toggle.page, .appearance)
        XCTAssertEqual(toggle.group, "motion")
        XCTAssertTrue(SettingsIndex.find("animate downloads").contains { $0.id == key })
        prefs.animatesDownloads = true
        XCTAssertTrue(Preferences().animatesDownloads)
    }
}
