import Foundation
import XCTest
@testable import EdenCore

/// This device's sync id (DeviceID): kept on the hardware it was made on,
/// made again on hardware that settings were carried to from another, as
/// Migration Assistant or a backup restored on a new iPhone carry them.
final class DeviceIDTests: XCTestCase {
    private let suite = "eden.tests.device-id.\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suite) ?? .standard }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testMadeOnceAndKeptOnTheSameHardware() {
        let first = DeviceID.current(in: defaults, hardware: "MAC-A")
        XCTAssertFalse(first.isEmpty)
        XCTAssertEqual(DeviceID.current(in: defaults, hardware: "MAC-A"), first)
    }

    func testOtherHardwareMakesItsOwn() {
        let first = DeviceID.current(in: defaults, hardware: "MAC-A")
        let moved = DeviceID.current(in: defaults, hardware: "MAC-B")
        XCTAssertNotEqual(moved, first)
        XCTAssertEqual(DeviceID.current(in: defaults, hardware: "MAC-B"), moved)
    }

    /// An id kept by an Eden from before, with nothing beside it, is this
    /// device's own, and from then on is kept with this hardware's mark.
    func testAnIdFromBeforeIsAdopted() {
        defaults.set("KEPT", forKey: DeviceID.key)
        XCTAssertEqual(DeviceID.current(in: defaults, hardware: "MAC-A"), "KEPT")
        XCTAssertNotNil(defaults.string(forKey: DeviceID.hardwareKey))
        XCTAssertNotEqual(DeviceID.current(in: defaults, hardware: "MAC-B"), "KEPT")
    }

    /// Hardware that says nothing yet leaves the id kept as it is.
    func testHardwareSayingNothingKeepsTheId() {
        let first = DeviceID.current(in: defaults, hardware: "PHONE-A")
        XCTAssertEqual(DeviceID.current(in: defaults, hardware: nil), first)
        XCTAssertEqual(DeviceID.current(in: defaults, hardware: "PHONE-A"), first)
    }

    /// The settings never hold the hardware's word itself.
    func testTheHardwareIsKeptOnlyAsASaltedHash() {
        _ = DeviceID.current(in: defaults, hardware: "1234-ABCD")
        let mark = defaults.string(forKey: DeviceID.hardwareKey) ?? ""
        XCTAssertEqual(mark.count, 16)
        XCTAssertFalse(mark.contains("1234"))
        XCTAssertEqual(mark, DeviceID.hash("1234-ABCD"))
        XCTAssertNotEqual(DeviceID.hash("1234-ABCD"), DeviceID.hash("1234-ABCE"))
    }
}
