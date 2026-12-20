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

    func testTheFlightStartsAtTheClickAndEndsAtTheButton() {
        let start = DownloadFlight.point(from: click, to: foot, at: 0)
        let end = DownloadFlight.point(from: click, to: foot, at: 1)
        XCTAssertEqual(start.x, click.x, accuracy: 0.001)
        XCTAssertEqual(start.y, click.y, accuracy: 0.001)
        XCTAssertEqual(end.x, foot.x, accuracy: 0.001)
        XCTAssertEqual(end.y, foot.y, accuracy: 0.001)
    }

    func testItBowsUpAboveTheHigherEndButNoFurtherThanTheLift() {
        let highest = stride(from: 0.0, through: 1.0, by: 0.001)
            .map { DownloadFlight.point(from: click, to: foot, at: CGFloat($0)).y }
            .min() ?? .infinity
        XCTAssertLessThan(highest, click.y - 10)
        XCTAssertGreaterThanOrEqual(highest, click.y - DownloadFlight.lift)
    }

    func testItGlidesSlowOffAndSlowIn() {
        XCTAssertLessThan(DownloadFlight.glide(0.1), 0.1)
        XCTAssertEqual(DownloadFlight.glide(0.5), 0.5, accuracy: 0.001)
        XCTAssertGreaterThan(DownloadFlight.glide(0.9), 0.9)
    }

    func testAHighClickStaysInsideTheWindow() {
        let high = CGPoint(x: 1180, y: 26)
        let highest = stride(from: 0.0, through: 1.0, by: 0.001)
            .map { DownloadFlight.point(from: high, to: foot, at: CGFloat($0)).y }
            .min() ?? -.infinity
        XCTAssertGreaterThanOrEqual(highest, DownloadFlight.roof - 0.5)
    }

    func testItSwellsMidFlightAndLandsAtHalfItsSize() {
        XCTAssertEqual(DownloadFlight.scale(at: 0), 1, accuracy: 0.001)
        XCTAssertGreaterThan(DownloadFlight.scale(at: 0.4), 1.2)
        XCTAssertEqual(DownloadFlight.scale(at: 1), DownloadFlight.landing, accuracy: 0.001)
    }

    func testItFadesInAsItLiftsOffAndOutAsItLands() {
        XCTAssertEqual(DownloadFlight.opacity(at: 0), 0, accuracy: 0.001)
        XCTAssertEqual(DownloadFlight.opacity(at: DownloadFlight.fadeIn), 1, accuracy: 0.001)
        XCTAssertEqual(DownloadFlight.opacity(at: 0.5), 1, accuracy: 0.001)
        XCTAssertEqual(DownloadFlight.opacity(at: 1), 0, accuracy: 0.001)
    }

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

    func testFoldedButtonFollowsTheSidebarSide() {
        let size = CGSize(width: 1200, height: 800)
        let left = DownloadFlight.edgeCenter(in: size, onRight: false)
        let right = DownloadFlight.edgeCenter(in: size, onRight: true)
        XCTAssertEqual(left.x, 24)
        XCTAssertEqual(left.y, size.height - 24)
        XCTAssertEqual(right.x, size.width - left.x)
        XCTAssertEqual(right.y, left.y)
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
