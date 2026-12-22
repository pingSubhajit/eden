import AppKit
import Combine
import WebKit
import XCTest
@testable import Eden

@MainActor
final class CaptureSignTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "capture-sign-\(getpid())", 1)
        super.setUp()
    }

    func testScreenSharingAndRecordingShareOneMark() {
        let screen = Tab.Capture(screen: true)
        XCTAssertTrue(screen.any)
        XCTAssertFalse(screen.devices)
        XCTAssertEqual(screen.words(recording: false), ["Sharing the screen"])
        XCTAssertEqual(screen.words(recording: true), ["Sharing the screen"])
        XCTAssertEqual(Tab.Capture().words(recording: true), ["Recording"])
        XCTAssertTrue(Tab.Capture().words(recording: false).isEmpty)
    }

    func testPausedDevicesAreNamedAlongsideTheScreen() {
        let capture = Tab.Capture(camera: .active, microphone: .muted, screen: true)
        XCTAssertEqual(capture.words(recording: true), ["Using the camera", "Microphone paused", "Sharing the screen"])
        let paused = Tab.Capture(camera: .muted, microphone: .muted)
        XCTAssertTrue(paused.devices)
        XCTAssertEqual(paused.words(recording: false), ["Camera paused", "Microphone paused"])
    }

    func testSwitcherFollowsEvenMiddlePagesWithoutWakingThem() {
        _ = NSApplication.shared
        let tabs = (0..<4).map { _ in Tab(shy: true) }
        let switcher = TabSwitcher()
        switcher.partners[tabs[0].id] = tabs.dropFirst().map(\.id)
        let pages = switcher.pages(on: tabs[0]) { id in tabs.first { $0.id == id } }
        XCTAssertEqual(pages.map(\.id), tabs.map(\.id))
        XCTAssertTrue(CaptureSign.words(pages).isEmpty)
        let changes = TabsChanging()
        changes.follow(pages)
        var updates = 0
        let watch = changes.objectWillChange.sink { updates += 1 }
        defer { watch.cancel() }
        tabs[1].recording = true
        tabs[2].recording = true
        XCTAssertEqual(CaptureSign.words(pages), "Recording")
        tabs[1].recording = false
        XCTAssertEqual(CaptureSign.words(pages), "Recording")
        tabs[2].recording = false
        XCTAssertTrue(CaptureSign.words(pages).isEmpty)
        XCTAssertEqual(updates, 4)
        changes.follow([tabs[0]])
        tabs[2].recording = true
        XCTAssertEqual(updates, 4)
        XCTAssertTrue(tabs.allSatisfy { $0.built == nil })
    }
}
