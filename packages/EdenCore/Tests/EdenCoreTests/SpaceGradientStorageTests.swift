import XCTest
@testable import EdenCore

final class SpaceGradientStorageTests: XCTestCase {
    private let gradient = SpaceGradient(colours: ["#11CAFE", "#42CA83", "#CE6342"], angle: 45, grain: true)

    func testOldFilesAndDamagedLooksKeepTheirSpaces() throws {
        let home = #"{"id":"00000000-0000-0000-0000-000000000001","name":"Personal","colour":0}"#
        let old = try SpacesFile.decode(Data("[\(home)]".utf8))
        XCTAssertEqual(old, [Space.first()])
        let written = String(decoding: try SpacesFile.encode(old), as: UTF8.self)
        XCTAssertFalse(written.contains("gradient"))
        XCTAssertFalse(written.contains("strength"))

        for broken in ["null", "true", "[]", #"{"colours":["bad"]}"#, #"{"colours":[1,2]}"#] {
            let work = """
            {"id":"\(UUID())","name":"Work","colour":2,"gradient":\(broken),"strength":"unknown","sharesSignIns":true}
            """
            let list = try SpacesFile.decode(Data("[\(home),\(work)]".utf8))
            XCTAssertEqual(list.count, 2)
            let last = try XCTUnwrap(list.last)
            XCTAssertEqual(last.colour, 2)
            XCTAssertEqual(last.sharesSignIns, true)
            XCTAssertFalse(last.gradient?.usable == true)
            XCTAssertEqual(last.strength, .subtle)
        }
    }

    func testOnlyValidStopsReachTheEditorAndAnglesAreBounded() throws {
        let text = ##"{"colours":["bad","#112233","445566","#AABBCC","#000000"]}"##
        let value = try JSONDecoder().decode(SpaceGradient.self, from: Data(text.utf8))
        XCTAssertEqual(value.stopsInUse, ["#112233", "445566", "#AABBCC"])
        XCTAssertEqual(value.angle, 135)
        XCTAssertFalse(value.grain)
        XCTAssertEqual(SpaceGradient(colours: [], angle: -90).angle, 270)
        XCTAssertEqual(SpaceGradient(colours: [], angle: .infinity).angle, 135)
    }

    func testSyncSeparatesTheLookFromTheSpaceAndClearsIt() throws {
        let work = Space(id: UUID(), name: "Work", colour: 2, icon: "leaf", sharesSignIns: true)
        let plain = SyncItems.spaces([Space.first(), work])
        var edited = work
        edited.gradient = gradient
        edited.strength = .vivid
        let list = try SpacesFile.decode(SpacesFile.encode([Space.first(), edited]))
        XCTAssertEqual(list, [Space.first(), edited])
        let looks = SyncItems.spaces(list, base: plain)
        let key = SyncItems.gradientKey(work.id), strength = SyncItems.strengthKey(work.id)
        XCTAssertEqual(looks[SyncItems.spaceKey(work.id)], plain[SyncItems.spaceKey(work.id)])
        XCTAssertTrue(SyncItems.understood(key, try XCTUnwrap(looks[key])))
        XCTAssertEqual(looks[strength], #""vivid""#)

        var local = work
        local.sharesSignIns = false
        local.downloads = "/local"
        let received = SyncItems.applySpaces(looks, to: [local], profile: Space.personalProfileID, home: Space.firstID)
        XCTAssertEqual(received.last?.gradient, gradient)
        XCTAssertEqual(received.last?.strength, .vivid)
        XCTAssertEqual(received.last?.downloads, local.downloads)
        XCTAssertEqual(received.last?.sharesSignIns, false)
        XCTAssertEqual(SyncItems.spaces(received, base: looks), looks)

        let newer = SyncMerge.pass(current: looks, base: nil, theirs: [], device: "new", now: 10)
        let older = SyncMerge.pass(current: plain, base: newer, theirs: [], device: "old", now: 20,
                                   understood: { SyncItems.appearanceSpace($0) == nil && SyncItems.understood($0, $1) })
        XCTAssertEqual(older, newer)
        let clear = SyncMerge.pass(current: plain, base: older, theirs: [], device: "new", now: 30,
                                   understood: SyncItems.understood)
        XCTAssertNil(try XCTUnwrap(clear[key]).v)
        XCTAssertNil(try XCTUnwrap(clear[strength]).v)
        let result = SyncItems.applySpaces(SyncMerge.live(clear), to: received, profile: Space.personalProfileID, home: Space.firstID)
        XCTAssertEqual(result, [Space.first(), local])
    }

    func testAnUnknownLookSurvivesASyncPass() {
        let home = Space.first()
        var items = SyncItems.spaces([home])
        let key = SyncItems.gradientKey(home.id)
        items[key] = #"{"colours":"new format"}"#
        items[SyncItems.strengthKey(home.id)] = #""ultra""#
        let applied = SyncItems.applySpaces(items, to: [], profile: Space.personalProfileID, home: home.id)
        XCTAssertEqual(applied, [home])
        let base = SyncMerge.pass(current: items, base: nil, theirs: [], device: "new", now: 10)
        XCTAssertEqual(SyncMerge.stamp(current: SyncItems.spaces(applied), base: base, device: "mac", now: 20,
                                       understood: SyncItems.understood), base)
    }
}
