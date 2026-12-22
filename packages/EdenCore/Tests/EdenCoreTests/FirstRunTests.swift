import XCTest
#if os(macOS)
import SwiftUI
#endif
@testable import EdenCore

final class FirstRunTests: XCTestCase {
    #if os(macOS)
    @MainActor
    func testSyncNoteKeepsItsHeightWhenTheSwitchChanges() {
        func height(_ enabled: Bool, width: CGFloat) -> CGFloat {
            NSHostingView(rootView: WelcomeSyncNote(enabled: enabled)
                .lineSpacing(FirstPages.leading).frame(width: width)).fittingSize.height
        }
        let wide = 404 - 2 * FirstPages.paperInset
        XCTAssertGreaterThan(height(true, width: 210), height(true, width: wide))
        for width in [wide, 210] {
            XCTAssertEqual(height(false, width: width), height(true, width: width))
        }
    }
    #endif

    func testLandscapeMovesLessThanItsPageAndSettlesAtTheOrigin() {
        for distance in [CGFloat(-280), -16, 0, 16, 280] {
            let horizon = distance + FirstPages.parallax(distance, enabled: true)
            XCTAssertEqual(horizon, distance * 0.64, accuracy: 0.01)
            XCTAssertEqual(FirstPages.parallax(distance, enabled: false), 0)
        }
    }

    func testWelcomeReaderKeepsTheDateAndHidesSiteMetadata() throws {
        let source = "---\ntitle: Terms of Use\neffective: 2026-12-19\n---\n\n## Scope\n\nOur terms.\n"
        XCTAssertEqual(WelcomeDocument.paragraphs(in: source), ["Effective 2026-12-19", "## Scope", "Our terms."])
        let privacy = try XCTUnwrap(URL(string: "https://edenbrowser.site/privacy#questions"))
        XCTAssertEqual(WelcomeDocument(link: privacy), .privacy)
        let external = try XCTUnwrap(URL(string: "https://example.org/terms"))
        XCTAssertNil(WelcomeDocument(link: external))
    }

    func testFinishingIsOneWayAndAJoiningDeviceNeverDeletesIt() {
        var items: [String: String] = [:]
        FirstRun.record(finished: false, agreed: [:], in: &items)
        XCTAssertTrue(items.isEmpty)
        FirstRun.record(finished: true, agreed: [:], in: &items)
        XCTAssertTrue(FirstRun.known(items))
        let base = SyncMerge.stamp(current: items, base: [:], device: "phone", now: 1)
        var joining: [String: String] = [:]
        FirstRun.record(finished: false, agreed: SyncMerge.live(base), in: &joining)
        XCTAssertEqual(SyncMerge.stamp(current: joining, base: base, device: "mac", now: 2), base)
        XCTAssertFalse(FirstRun.known([FirstRun.completion: "false"]))
        XCTAssertFalse(FirstRun.known([FirstRun.completion: "bad"]))
    }

    func testOnlyANewSetupOpensGuidesAndAnIncomingPageStaysInFront() {
        XCTAssertEqual(FirstRun.guides(.finished, replay: false, hasPage: false), .foreground)
        XCTAssertEqual(FirstRun.guides(.finished, replay: true, hasPage: false), .none)
        XCTAssertEqual(FirstRun.guides(.finished, replay: false, hasPage: true), .background)
        XCTAssertEqual(FirstRun.guides(.skip, replay: false, hasPage: false), .none)
        XCTAssertEqual(FirstRun.guides(.newTab, replay: false, hasPage: false), .none)
    }

    func testOnlyRecentWebPagesCanBeResumed() {
        let page = DeviceTabs.Page(url: "https://example.org/river", title: "River", scroll: 0.45, reading: true)
        var device = DeviceTabs(device: "a", name: "My Mac", kind: .mac, tabs: [page], at: 100, front: 0, seen: 100)
        let offer = FirstRun.resume(from: [device], now: 120)
        XCTAssertEqual(offer?.page, page)
        XCTAssertNil(FirstRun.resume(from: [device], now: 100 + DeviceTabs.continueLife))
        device.tabs[0].url = "file:///private/page"
        XCTAssertNil(FirstRun.resume(from: [device], now: 120))
        device.tabs[0].url = "https://user:pass@example.org"
        XCTAssertNil(FirstRun.resume(from: [device], now: 120))
    }

    func testOnlyTheFourBundledGuidePagesAreServedAndAllStayLocal() throws {
        for guide in FieldGuide.allCases {
            let url = try XCTUnwrap(guide.url)
            XCTAssertEqual(FieldGuide(url: url), guide)
            XCTAssertNil(Continuity.page(url))
            XCTAssertNil(FieldGuide(url: url.appendingPathComponent("file")))
            let text = String(decoding: guide.document(), as: UTF8.self)
            XCTAssertTrue(text.contains("<title>\(guide.title)</title>"))
            XCTAssertTrue(text.contains("default-src 'none'"))
            // Only a font of the system's follows the reader's text size.
            XCTAssertTrue(text.contains("html{font:-apple-system-body}"))
        }
        for invalid in ["eden-guide://field/?file=a", "eden-guide://other/", "https://field/", "eden-guide://a@field/"] {
            XCTAssertNil(FieldGuide(url: try XCTUnwrap(URL(string: invalid))))
        }
    }

    /// Both open on iPhone and iPad alike, beside a bottom bar or a sidebar.
    func testThePhoneAndPadGuidesHoldInBothLayouts() {
        let train = String(decoding: FieldGuide.train.document(), as: UTF8.self)
        let next = FieldGuide.devices.title
        XCTAssertTrue(train.contains("If the address bar is at the bottom, swipe across it to turn to “\(next)”."))
        XCTAssertTrue(train.contains("If your tabs are in a sidebar, tap the page’s name there."))
        XCTAssertTrue(train.contains("the tab overview or the sidebar"))
        let devices = String(decoding: FieldGuide.devices.document(), as: UTF8.self)
        XCTAssertTrue(devices.contains("choose the page you left here."))
        XCTAssertFalse(devices.contains("your phone"))
    }
}
