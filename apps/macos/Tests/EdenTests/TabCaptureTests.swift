import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import Eden

@available(macOS 15.4, *)
@MainActor
final class TabCaptureTests: XCTestCase {
    private var browser: Browser!
    private var windows: [NSWindow] = []
    private var activationPolicy: NSApplication.ActivationPolicy!
    private let permission = CapturePermission()

    override class func setUp() {
        setenv("EDEN_PROBE", "tab-capture-\(getpid())", 1)
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        browser = Browser(record: WindowRecord())
        browser.closeAll()
    }

    override func tearDown() {
        browser.forgetCaptureChoices()
        browser.closeAll()
        browser = nil
        for window in windows {
            if let web = window.contentView as? WKWebView {
                web.setCameraCaptureState(.none, completionHandler: nil)
                web.setMicrophoneCaptureState(.none, completionHandler: nil)
            }
            window.close()
        }
        windows = []
        NSApp.setActivationPolicy(activationPolicy)
    }

    func testClosingTabEndsCaptureWithoutStoppingAnotherTab() async throws {
        let tab = try await capture()
        let other = try await capture()
        let web = tab.web
        let otherWeb = other.web
        browser.close(tab)
        try await checkClosed(tab, web)
        XCTAssertTrue(browser.tabs.contains { $0 === other })
        XCTAssertEqual(otherWeb.cameraCaptureState, .active)
        XCTAssertEqual(otherWeb.microphoneCaptureState, .active)
    }

    /// The last tab closed ends its capture and leaves nothing in front:
    /// no empty tab is made in its place.
    func testClosingLastTabEndsCaptureAndLeavesNothingInFront() async throws {
        let tab = try await capture()
        let web = tab.web
        XCTAssertEqual(browser.tabs.count, 1)
        browser.close(tab)
        try await checkClosed(tab, web)
        XCTAssertTrue(browser.tabs.isEmpty, "no empty tab made in its place")
    }

    func testClosingPinnedTabEndsCaptureAndKeepsPin() async throws {
        let tab = try await capture()
        tab.pin = "C"
        let web = tab.web
        browser.close(tab)
        try await checkClosed(tab, web)
        XCTAssertTrue(browser.tabs.contains { $0 === tab })
        XCTAssertTrue(tab.asleep)
        XCTAssertEqual(tab.pin, "C")
    }

    func testClosingAllTabsEndsItsCapture() async throws {
        let tab = try await capture()
        let web = tab.web
        browser.closeAll()
        try await checkClosed(tab, web)
        XCTAssertTrue(browser.tabs.isEmpty)
    }

    func testSleepingTabEndsBothTracksWhileItsPageIsStillAlive() async throws {
        let tab = try await capture()
        let web = tab.web
        // Sleep uses the same capture teardown as close, but gives the old
        // page time to answer before WebKit closes it.
        tab.sleep(picture: nil)
        XCTAssertNil(tab.built)
        XCTAssertFalse(tab.capture.any)
        try await checkTracksEnded(web)
        XCTAssertFalse(tab.capture.any)
    }

    func testMarksFollowEachTrackAndPlaybackMuteIsSeparate() async throws {
        let tab = try await capture()
        let web = tab.web
        tab.toggleMute()
        tab.pauseCamera(true)
        try await waitUntil("only the camera is paused") {
            tab.capture == Eden.Tab.Capture(camera: .muted, microphone: .active)
        }
        XCTAssertEqual(CaptureSign.words([tab]), "Camera paused, Using the microphone")
        tab.pauseCamera(false)
        try await waitUntil("camera resumes") { tab.capture.camera == .active }
        _ = try await web.evaluateJavaScript("window.captureStream.getAudioTracks()[0].stop()")
        try await waitUntil("only the camera remains") { tab.capture == Eden.Tab.Capture(camera: .active) }
        _ = try await web.evaluateJavaScript("window.captureStream.getVideoTracks()[0].stop()")
        try await waitUntil("no marks") { !tab.capture.any }
        XCTAssertTrue(tab.muted)
    }

    func testClosingWhilePausedDropsWaitingRequestsOnce() async throws {
        let tab = try await capture()
        let web = tab.web
        tab.pauseMicrophone(true)
        try await waitUntil("microphone pauses") { tab.capture.microphone == .muted }
        var dropped = 0
        for _ in 0..<2 {
            XCTAssertTrue(tab.holdWhilePaused(again: { XCTFail("closed page resumed") }, drop: { dropped += 1 }))
        }
        browser.close(tab)
        try await checkClosed(tab, web)
        XCTAssertEqual(dropped, 2)
        XCTAssertFalse(tab.holdWhilePaused(again: {}, drop: {}))
        tab.pauseMicrophone(false)
        XCTAssertNil(tab.built)
        XCTAssertEqual(dropped, 2)
    }

    func testTwoRecordingTabsUpdateIndependentlyUnderOnePillLine() async throws {
        Browsers.register(browser)
        defer { Browsers.discard(browser) }
        let first = try await capture()
        let second = try await capture()
        let id = "test-recorder"
        let pill = RecordingIndicator.shared
        ExtensionCapture.shared.watch(first.web, id: id)
        XCTAssertTrue(first.recording)
        XCTAssertFalse(second.recording)
        ExtensionCapture.shared.watch(second.web, id: id)
        XCTAssertTrue(second.recording)
        XCTAssertEqual(pill.lines.filter { $0.id == id }.count, 1)

        _ = try await first.web.evaluateJavaScript("window.captureStream.getTracks().forEach(track => track.stop())")
        try await waitUntil("first recording ends") { !first.recording && !first.capture.any }
        XCTAssertTrue(second.recording)
        XCTAssertEqual(pill.lines.filter { $0.id == id }.count, 1)
        pill.stop(id)
        try await waitUntil("the pill stops the remaining recording") {
            !second.recording && !second.capture.any && !pill.lines.contains { $0.id == id }
        }
    }

    func testCaptureFitsBetweenSpeakerShortcutAndCloseInNarrowRows() async throws {
        let tab = try await capture()
        tab.recording = true
        for width in [Metrics.sideMin - 20, Metrics.side - 20] {
            var marks = CGRect.zero
            let row = HStack(spacing: Metrics.rowSpacing) {
                Color.clear.frame(width: 17)
                Speaker(tab: tab)
                CaptureSign(tab: tab)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("row")) } action: { marks = $0 }
                TabShortcutNumber(number: 1)
                RowCross()
            }
            .padding(.leading, Metrics.rowInset)
            .padding(.trailing, Metrics.rowCrossInset)
            .frame(width: width, height: 28, alignment: .leading)
            .captureButtons(tab: tab, colour: Palette.muted, interactive: true)
            .coordinateSpace(name: "row")
            let host = NSHostingView(rootView: row)
            host.frame = CGRect(x: 0, y: 0, width: width, height: 28)
            host.layoutSubtreeIfNeeded()
            try await waitUntil("capture mark laid out") { marks.width > 0 }
            XCTAssertGreaterThanOrEqual(marks.minX, Metrics.rowInset + 17 + RowCross.size + 2 * Metrics.rowSpacing)
            XCTAssertLessThanOrEqual(marks.maxX, width - Metrics.rowCrossInset - RowCross.size - 15 - 2 * Metrics.rowSpacing)
            if width == Metrics.side - 20 { XCTAssertGreaterThan(marks.width, 34, "both buttons and the recording mark") }
            withExtendedLifetime(host) {}
        }
    }

    func testRefusingCameraStopsOnlyMatchingSiteAndDevice() async throws {
        let target = try await capture(shy: false, origin: "http://localhost")
        let other = try await capture(shy: false, origin: "http://localhost:8001")
        let privateTab = try await capture(shy: true, origin: "http://localhost")
        let web = target.web, otherWeb = other.web, privateWeb = privateTab.web
        let microphone = web.microphoneCaptureState
        let otherCamera = otherWeb.cameraCaptureState, otherMic = otherWeb.microphoneCaptureState
        let privateCamera = privateWeb.cameraCaptureState, privateMic = privateWeb.microphoneCaptureState
        XCTAssertNotEqual(web.cameraCaptureState, .none)
        XCTAssertNotEqual(otherCamera, .none)
        XCTAssertNotEqual(privateCamera, .none)
        browser.setSitePermission(false, kind: .camera, origin: "http://localhost")
        try await waitUntil("camera stops") { web.cameraCaptureState == .none }
        let videoState = try await web.evaluateJavaScript("window.captureStream.getVideoTracks()[0].readyState") as? String
        XCTAssertEqual(videoState, "ended")
        XCTAssertEqual(web.microphoneCaptureState, microphone)
        XCTAssertEqual(otherWeb.cameraCaptureState, otherCamera)
        XCTAssertEqual(otherWeb.microphoneCaptureState, otherMic)
        XCTAssertEqual(privateWeb.cameraCaptureState, privateCamera)
        XCTAssertEqual(privateWeb.microphoneCaptureState, privateMic)
    }

    func testRefusingMicrophoneStopsMatchingTabsAcrossWindows() async throws {
        let otherBrowser = Browser(record: WindowRecord())
        Browsers.register(otherBrowser)
        // Closed and out of Browsers.all again: left there, every later
        // suite's window would be a second window of the profile (#33).
        defer { Browsers.discard(otherBrowser) }
        let first = try await capture(shy: false)
        let second = try await capture(shy: false, owner: otherBrowser)
        let firstWeb = first.web, secondWeb = second.web
        let firstCamera = firstWeb.cameraCaptureState, secondCamera = secondWeb.cameraCaptureState
        XCTAssertNotEqual(firstWeb.microphoneCaptureState, .none)
        XCTAssertNotEqual(secondWeb.microphoneCaptureState, .none)
        browser.setSitePermission(false, kind: .microphone, origin: "http://localhost")
        try await waitUntil("microphones stop") { firstWeb.microphoneCaptureState == .none && secondWeb.microphoneCaptureState == .none }
        for web in [firstWeb, secondWeb] {
            let audioState = try await web.evaluateJavaScript("window.captureStream.getAudioTracks()[0].readyState") as? String
            XCTAssertEqual(audioState, "ended")
        }
        XCTAssertEqual(firstWeb.cameraCaptureState, firstCamera)
        XCTAssertEqual(secondWeb.cameraCaptureState, secondCamera)
    }

    func testRefusingCombinedRequestStopsBothDevices() async throws {
        let target = try await capture(shy: false, origin: "http://localhost")
        let web = target.web
        browser.setSitePermission(false, kind: .cameraAndMicrophone, origin: "http://localhost")
        try await checkTracksEnded(web)
    }

    private func capture(shy: Bool = true, origin: String = "http://localhost", owner: Browser? = nil) async throws -> Eden.Tab {
        let configuration = Web.configuration(shy: shy)
        // Refuse to use real hardware if WebKit removes its mock-device seam.
        guard configuration.preferences.responds(to: NSSelectorFromString("_setMockCaptureDevicesEnabled:")) else {
            throw XCTSkip("WebKit mock capture devices are unavailable")
        }
        let tab = Eden.Tab(shy: shy, configuration: configuration)
        let targetBrowser = owner ?? browser!
        targetBrowser.prepare(tab)
        targetBrowser.insert(tab, at: targetBrowser.tabs.count)
        let web = tab.web
        XCTAssertEqual(tab.capture, Eden.Tab.Capture())
        web.uiDelegate = permission
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 640, height: 480),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = web
        XCTAssertFalse(Bench.onScreen(window))
        window.orderBack(nil)
        XCTAssertFalse(Bench.onScreen(window))
        windows.append(window)
        web.loadHTMLString("<title>Capture fixture</title>", baseURL: URL(string: origin))
        try await waitUntil("load") { web.title == "Capture fixture" && !web.isLoading }
        _ = try await web.evaluateJavaScript("""
            window.captureResult = 'pending';
            navigator.mediaDevices.getUserMedia({video: true, audio: true}).then(stream => {
                window.captureStream = stream;
                window.captureResult = 'started';
            }, error => { window.captureResult = error.name; });
            void 0;
            """)
        try await waitUntil("capture starts") { web.cameraCaptureState == .active && web.microphoneCaptureState == .active }
        try await waitUntil("both marks appear") { tab.capture == Eden.Tab.Capture(camera: .active, microphone: .active) }
        try await waitUntil("stream returned") { try await web.evaluateJavaScript("window.captureResult !== 'pending'") as? Bool == true }
        let result = try await web.evaluateJavaScript("window.captureResult") as? String
        XCTAssertEqual(result, "started")
        XCTAssertFalse(Web.closed(web))
        let states = try await trackStates(web)
        XCTAssertEqual(states, ["live", "live"])
        return tab
    }

    private func checkClosed(_ tab: Eden.Tab, _ web: WKWebView) async throws {
        // Closing a tab closes its document even while we retain the view.
        // Only a document still open can answer a script about its tracks.
        XCTAssertNil(tab.built)
        XCTAssertFalse(tab.capture.any)
        XCTAssertFalse(tab.recording)
        guard web.responds(to: NSSelectorFromString("_close")) else {
            return try await checkTracksEnded(web)
        }
        try await waitForCaptureToStop(web)
        XCTAssertTrue(Web.closed(web))
    }

    private func waitForCaptureToStop(_ web: WKWebView) async throws {
        try await waitUntil("capture ends") { web.cameraCaptureState == .none && web.microphoneCaptureState == .none }
    }

    private func checkTracksEnded(_ web: WKWebView) async throws {
        // WebKit can keep its native capture indicators on for a few
        // seconds after the tracks stop. Read the document first.
        try await waitUntil("tracks end") { try await self.trackStates(web) == ["ended", "ended"] }
        try await waitForCaptureToStop(web)
    }

    private func trackStates(_ web: WKWebView) async throws -> [String]? {
        try await web.evaluateJavaScript("window.captureStream.getTracks().map(track => track.readyState)") as? [String]
    }

    private func waitUntil(_ description: String, _ condition: () async throws -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while try await condition() == false {
            guard Date() < deadline else {
                XCTFail("Timed out: \(description)")
                throw NSError(domain: "TabCaptureTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for WebKit capture state"])
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

@MainActor
private final class CapturePermission: NSObject, WKUIDelegate {
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }
}
