import XCTest
@testable import EdenCore

@MainActor
final class DefaultBrowserOfferTests: XCTestCase {
    private func day(_ day: Int) throws -> Date {
        try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: day, hour: 12)))
    }

    private func fresh() throws -> UserDefaults {
        let name = "eden-default-\(UUID().uuidString)"
        let settings = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return settings
    }

    private func ready(_ settings: UserDefaults) throws -> DefaultBrowserOffer {
        let offer = DefaultBrowserOffer(settings: settings)
        for i in [1, 1, 4] {
            offer.active(isDefault: false, now: try day(i))
            XCTAssertFalse(offer.visible)
        }
        offer.active(isDefault: false, now: try day(5))
        return offer
    }

    func testCountOnlyVisibleCardsOnceAcrossWindows() throws {
        let settings = try fresh()
        XCTAssertTrue(try ready(settings).visible)
        let offer = DefaultBrowserOffer(settings: settings)
        for i in [5, 12, 19] {
            offer.active(isDefault: false, now: try day(i))
            XCTAssertTrue(offer.visible)
            offer.appeared(now: try day(i))
            offer.appeared(now: try day(i))
            offer.leave()
            offer.active(isDefault: false, now: try day(i + 6))
            XCTAssertFalse(offer.visible)
        }
        offer.active(isDefault: false, now: try day(26))
        XCTAssertFalse(offer.visible)
    }

    func testNotNowAndOpeningSettingsBothWaitThirtyDays() throws {
        for declined in [false, true] {
            let settings = try fresh()
            let offer = try ready(settings)
            offer.appeared(now: try day(5))
            offer.respond(notNow: declined, now: try day(5))
            XCTAssertFalse(offer.visible)
            let next = DefaultBrowserOffer(settings: settings)
            next.active(isDefault: false, now: try day(34))
            XCTAssertFalse(next.visible)
            next.active(isDefault: false, now: try day(35))
            XCTAssertTrue(next.visible)
            next.appeared(now: try day(35))
            next.respond(notNow: true, now: try day(35))
            next.leave()
            next.active(isDefault: false, now: try day(65))
            XCTAssertEqual(next.visible, !declined)
        }
    }

    func testDefaultAndOlderDismissalsAreFinal() throws {
        let settings = try fresh()
        let offer = try ready(settings)
        offer.active(isDefault: nil)
        XCTAssertFalse(offer.visible)
        offer.active(isDefault: true)
        let later = DefaultBrowserOffer(settings: settings)
        later.active(isDefault: false)
        XCTAssertFalse(later.visible)
        let old = try fresh()
        old.set(false, forKey: FirstRun.defaultOffer)
        XCTAssertFalse(try ready(old).visible)
    }

    func testReviewBuildDoesNotConsumeTheRealOffer() throws {
        let settings = try fresh()
        let offer = DefaultBrowserOffer(settings: settings, preview: "sample")
        offer.active(isDefault: true)
        XCTAssertTrue(offer.visible)
        offer.appeared()
        offer.respond(notNow: true)
        offer.active(isDefault: false)
        XCTAssertFalse(offer.visible)
        XCTAssertTrue(try ready(settings).visible)
    }
}
