import AppKit
import EdenPluginAPI
import WebKit
import XCTest
@testable import DevToolsFull
import DevToolsLite

final class DevToolsTests: XCTestCase {
    @MainActor
    func testPrincipalClassesAndMenus() {
        XCTAssertEqual(NSStringFromClass(LitePlugin.self), "EdenDevToolsLite")
        XCTAssertEqual(NSStringFromClass(FullPlugin.self), "EdenDevToolsFull")
        XCTAssertEqual(LitePlugin.apiVersion, 1)
        XCTAssertEqual(FullPlugin.apiVersion, 1)
        let shared = ["lighthouse", "recorder", "device"]
        XCTAssertEqual(LitePlugin().menuItems().compactMap { $0["id"] }, shared)
        XCTAssertEqual(FullPlugin().menuItems().compactMap { $0["id"] }, ["devtools", "console", "pick"] + shared)
    }

    @MainActor
    func testPrivatePagesCannotStartEitherPackage() {
        _ = NSApplication.shared
        let host = TestHost()
        let full = FullPlugin()
        let lite = LitePlugin()
        let originalDefaults = DevDefaults.store
        full.start(host: host)
        lite.start(host: host)
        defer {
            full.shutdown()
            lite.shutdown()
            DevDefaults.store = originalDefaults
        }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let ephemeral = WKWebView(frame: .zero, configuration: configuration)
        let page = WKWebView(frame: .zero)
        host.privatePage = page
        for web in [page, ephemeral] {
            for item in ["devtools", "console", "pick", "lighthouse", "recorder", "device"] {
                full.open(item, webView: web)
                lite.open(item, webView: web)
                XCTAssertFalse(full.isOpen(webView: web), item)
                XCTAssertFalse(lite.isOpen(webView: web), item)
            }
            XCTAssertFalse(full.inspect(at: .zero, webView: web))
            XCTAssertNil(full.sharedSession(web))
        }
        XCTAssertTrue(host.defaults.dictionaryRepresentation().isEmpty)
        host.privatePage = nil
        full.open("console", webView: page)
        XCTAssertTrue(full.inspecting(webView: page))
    }

    @MainActor
    func testCancelledAuditDoesNotLoadOverTheNextPage() async throws {
        _ = NSApplication.shared
        let web = WKWebView(frame: .zero)
        let tools = FullPlugin()
        let session = DevToolsSession(web: web, plugin: tools)
        let first = try XCTUnwrap(URL(string: "data:text/html,First"))
        web.load(URLRequest(url: first))
        for _ in 0..<200 where web.isLoading || web.url == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(web.url, first)
        session.lighthouse.run()
        for _ in 0..<200 where web.url?.absoluteString != "about:blank" {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(web.url?.absoluteString, "about:blank")
        session.lighthouse.cancel()
        let next = try XCTUnwrap(URL(string: "data:text/html,Next"))
        web.load(URLRequest(url: next))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(web.url, next)
    }

    @MainActor
    func testStoppingReloadRecordingCancelsItsAutomaticStop() async throws {
        _ = NSApplication.shared
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        web.isInspectable = true
        let preferences = web.configuration.preferences
        let selector = NSSelectorFromString("_setDeveloperExtrasEnabled:")
        try XCTSkipUnless(preferences.responds(to: selector) && DeveloperInspectorLink.available(web))
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(preferences.method(for: selector), to: Setter.self)(preferences, selector, true)
        let page = try XCTUnwrap(URL(string: "data:text/html,Recording"))
        web.load(URLRequest(url: page))
        for _ in 0..<200 where web.isLoading || web.url == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(web.url, page)
        let session = DeveloperToolsSession(web: web, after: nil)
        defer { _ = session.disconnect() }
        func wait(until done: () -> Bool) async throws {
            for _ in 0..<200 {
                if done() { return }
                try await Task.sleep(for: .milliseconds(40))
            }
            XCTFail(session.message ?? "The inspector did not reach the expected state")
            throw CancellationError()
        }
        try await wait { session.ready }
        session.toggleTimeline(reloading: true)
        try await wait { session.recordingTimeline && session.recordingReload && !web.isLoading }
        session.toggleTimeline()
        try await wait { !session.recordingTimeline }
        session.toggleTimeline()
        try await wait { session.recordingTimeline }
        // The old two-second delay must not stop this manual recording.
        try await Task.sleep(for: .milliseconds(2400))
        XCTAssertTrue(session.recordingTimeline)
        session.toggleTimeline()
        try await wait { !session.recordingTimeline }
        session.toggleTimeline(reloading: true)
        try await wait { session.recordingTimeline }
        try await wait { !session.recordingTimeline }
        XCTAssertFalse(session.timeline.isEmpty)
        await session.disconnect().value
    }

    @MainActor
    func testDisconnectStopsAnObserverHeldWithoutAPanel() async throws {
        _ = NSApplication.shared
        let web = WKWebView(frame: .zero)
        web.loadHTMLString("<p>Page</p>", baseURL: nil)
        for _ in 0..<200 where web.isLoading { try await Task.sleep(for: .milliseconds(10)) }
        let session = DeveloperToolsSession(web: web, after: nil)
        let world = DeveloperLiveMetricsModel.world
        await DeveloperLiveMetricsModel.hold(web, true)
        let query = "return Boolean(window.__edenDeveloperLoad)"
        let before = try await web.callAsyncJavaScript(query, arguments: [:], in: nil, contentWorld: world)
        XCTAssertEqual(before as? Bool, true)
        await session.disconnect().value
        let after = try await web.callAsyncJavaScript(query, arguments: [:], in: nil, contentWorld: world)
        XCTAssertEqual(after as? Bool, false)
    }

    @MainActor
    func testDisconnectDropsSourcesAndCancelsSearch() async {
        _ = NSApplication.shared
        let web = WKWebView(frame: .zero)
        let session = DeveloperToolsSession(web: web, after: nil)
        let tabs = DeveloperSourceTabs.of(session)
        let search = DeveloperSourcesSearchModel.of(session)
        let resource = SourceResource(frame: "main", url: "https://example.test/app.js", type: "Script")
        tabs.note(resource)
        tabs.unsaved.insert(resource.url)
        XCTAssertNotNil(tabs.document(for: resource, text: "let value = 1"))
        search.query = "value"
        search.search()
        XCTAssertTrue(search.searching)
        XCTAssertTrue(DeveloperSourceTabs.of(session) === tabs)
        XCTAssertTrue(DeveloperSourcesSearchModel.of(session) === search)

        let disconnect = session.disconnect()
        XCTAssertTrue(tabs.tabs.isEmpty)
        XCTAssertTrue(tabs.unsaved.isEmpty)
        XCTAssertNil(tabs.document(for: resource, text: nil))
        XCTAssertTrue(search.query.isEmpty)
        XCTAssertFalse(search.searching)
        XCTAssertNil(DeveloperSessionModels.existing(DeveloperSourceTabs.self, for: session))
        XCTAssertNil(DeveloperSessionModels.existing(DeveloperSourcesSearchModel.self, for: session))
        XCTAssertNil(DeveloperSourceTabs.of(session).document(for: resource, text: "late"))
        await disconnect.value
        XCTAssertNil(search.status)
        XCTAssertTrue(search.results.isEmpty)
    }

    @MainActor
    func testShutdownWaitsForBothPagesAfterRapidSwitch() async {
        _ = NSApplication.shared
        let plugin = FullPlugin()
        let first = WKWebView(frame: .zero)
        let second = WKWebView(frame: .zero)
        let session = DeveloperTools.shared.open(web: first, panel: .sources)
        let tabs = DeveloperSourceTabs.of(session)
        let next = DeveloperTools.shared.open(web: second, panel: .sources)
        let search = DeveloperSourcesSearchModel.of(next)
        plugin.shutdown()
        XCTAssertNil(tabs.session)
        XCTAssertNil(search.session)
        let released = expectation(description: "Both pages were released")
        released.expectedFulfillmentCount = 2
        var count = 0
        for web in [first, second] {
            plugin.whenReleased(webView: web) {
                count += 1
                released.fulfill()
            }
        }
        XCTAssertEqual(count, 0)
        await fulfillment(of: [released], timeout: 3)
        XCTAssertEqual(count, 2)
        XCTAssertFalse(plugin.inspecting(webView: first))
        XCTAssertFalse(plugin.inspecting(webView: second))
    }

    func testRecordingRoundTripAndRefusedSteps() throws {
        let flow = try Recording(file: Data(##"{"title":"Flow","steps":[{"type":"navigate","url":"https://example.test/"},{"type":"click","selectors":[["#submit"]]}]}"##.utf8))
        XCTAssertEqual(try Recording(file: XCTUnwrap(flow.data)), flow)
        for step in [
            #"{"type":"navigate","url":"javascript:void(0)"}"#,
            #"{"type":"navigate","url":"file:///tmp/test"}"#,
            #"{"type":"evaluate","expression":"1+1"}"#,
            ##"{"type":"click","selectors":[["#item"]],"frame":[0]}"##,
            #"{"type":"setViewport","width":50000,"height":800}"#,
            #"{"type":"scroll","x":true}"#,
        ] {
            let data = Data(#"{"steps":[\#(step)]}"#.utf8)
            XCTAssertThrowsError(try Recording(file: data), step)
        }
    }

    func testLighthouseSkipsMissingMetrics() {
        XCTAssertEqual(LighthouseScoring.score(200, p10: 100, median: 200), 0.5)
        XCTAssertNil(LighthouseScoring.weighted([(nil, 10), (1, 0)]))
        XCTAssertEqual(LighthouseScoring.weighted([(nil, 10), (1, 3), (0, 1)]), 0.75)
    }

    @MainActor
    func testDeviceSizeIsBounded() {
        XCTAssertEqual(DeviceEmulation.clamp(-100), 50)
        XCTAssertEqual(DeviceEmulation.clamp(390), 390)
        XCTAssertEqual(DeviceEmulation.clamp(Int.max), 4096)
    }

    @MainActor
    func testOnlyWebKitCanHostTheInspectorBridge() throws {
        let frontend = try XCTUnwrap(URL(string: "inspector-resource:///Main.html"))
        XCTAssertTrue(DeveloperInspectorLink.isInspectorPage(frontend))
        for address in ["https://example.test/Main.html", "file:///tmp/Main.html", "inspector-resource://example.test/Main.html"] {
            XCTAssertFalse(DeveloperInspectorLink.isInspectorPage(URL(string: address)))
        }
    }

    @MainActor
    func testWorkspaceAndOverridesStayInTheirFolders() throws {
        XCTAssertTrue(DeveloperWorkspace.allowsAutomaticFolders("http://localhost:8000/"))
        XCTAssertFalse(DeveloperWorkspace.allowsAutomaticFolders("https://localhost.example.test"))
        XCTAssertNil(DeveloperLocalOverrides.relativePath(for: "file:///tmp/demo.js"))
        let path = try XCTUnwrap(DeveloperLocalOverrides.relativePath(for: "https://example.test/..%2F..%2Fdemo.js"))
        XCTAssertFalse(path.split(separator: "/").contains(".."))
    }

    func testConsoleSourceLinkRetainsLineAndURL() throws {
        let link = try XCTUnwrap(ConsoleLinks.find(in: "https://example.test/app.js:14:3").first)
        let url = try XCTUnwrap(ConsoleLinks.target(link))
        XCTAssertEqual(url.scheme, "eden-console")
        let source = try XCTUnwrap(ConsoleLinks.source(url))
        XCTAssertEqual(source.url, "https://example.test/app.js")
        XCTAssertEqual(source.line, 14)
    }

    @MainActor
    func testElementsStyleHelpers() {
        XCTAssertGreaterThan(DeveloperContrastFix.apca(.black, .white), 100)
        let flow = DeveloperLayoutEditor.autoFlow("column dense")
        XCTAssertTrue(flow.dense)
        XCTAssertEqual(flow.direction, "column")
        XCTAssertTrue(DeveloperStyleFilter.matches("COLOR: blue", "/^color:.*blue$/"))
        let order = DeveloperStyleEditing.setting("color", to: ["color"], in: ["display", "color", "gap", "color"]) { $0 }
        XCTAssertEqual(order, ["display", "color", "gap"])
        let width = "calc(50% - var(--gap) * 2)"
        XCTAssertEqual(DeveloperStyleEditing.mathSteps(width).last, width)
    }

    func testEscapeRespectsFocusAndOpenPanels() {
        var state = DeveloperToolsKeyState()
        func escape() -> DeveloperToolsKeyAction? {
            DeveloperToolsKeyRouting.action(keyCode: DeveloperToolsKeyRouting.escape, key: "", flags: [], state: state)
        }
        XCTAssertEqual(escape(), .toggleDrawer)
        state.focus = .editor
        XCTAssertNil(escape())
        state.focus = .panel
        state.panel = .network
        state.detailsOpen = true
        XCTAssertEqual(escape(), .closeDetails)
        state.commandMenuOpen = true
        XCTAssertEqual(escape(), .commandMenuClose)
    }

    func testHeapRejectsOverflowBeforeAddingRetainedSizes() throws {
        func heap(_ size: Int) throws -> DeveloperHeapSnapshot {
            try DeveloperHeapSnapshot(json: """
                {"nodes":[0,\(size),0,0,1,1,1,0],"nodeClassNames":["Root","Child"],"edges":[0,1,0,0]}
                """)
        }
        XCTAssertEqual(try heap(12).totalSize, 13)
        XCTAssertThrowsError(try heap(-1))
        XCTAssertThrowsError(try heap(Int.max))
    }

    @MainActor
    func testTraceRejectsOverflowBeforeBuildingTheChart() {
        let traces = [
            #"[{"ph":"X","name":"FunctionCall","ts":1e308,"dur":1e308}]"#,
            #"[{"type":"FunctionCall","startTime":0,"endTime":1e308}]"#,
            #"[{"ph":"I","name":"Mark","ts":-1e308}]"#
        ]
        for trace in traces {
            XCTAssertThrowsError(try DeveloperPerformanceTrace.recording(from: Data(trace.utf8)))
        }
    }

    @MainActor
    func testPerformanceRecordingBoundsAndSourceMapExport() throws {
        let source = "https://example.test/main.js"
        let timings: [DeveloperToolsSession.Timing] = [
            .init(type: "RecordingBounds", start: 2, end: 2.02),
            .init(type: "FunctionCall", start: 1.99, end: 2.01),
        ]
        let traces: [[String: Any]] = [
            ["timestamp": 1.995, "stackFrames": [["url": source, "line": 7]]],
            ["timestamp": 2.003, "stackFrames": [["name": "native"], ["url": source, "line": 12, "column": 2]]],
            ["timestamp": 2.010, "stackFrames": [["url": source, "line": 12, "column": 4]]],
        ]
        let lines = DeveloperLineProfile(traces, within: timings).lines(of: source, original: nil) { line, _ in line }
        let script = DeveloperPerformanceScript(url: source, text: "const value = 42;",
                                                 mapText: #"{"version":3,"sources":["original.js"],"mappings":"AAAA"}"#,
                                                 mapURL: "https://example.test/main.js.map")
        XCTAssertNil(lines[7])
        XCTAssertGreaterThan(lines[12] ?? 0, 0)
        XCTAssertTrue(DeveloperToolsSession.withinRecording(timings, from: 2).allSatisfy { $0.start >= 2 })

        let data = try DeveloperPerformanceTrace.export(timings, scripts: [script])
        let loaded = try DeveloperPerformanceTrace.recording(from: data)
        let first = try XCTUnwrap(loaded.scripts?.first)
        XCTAssertEqual(first.url, source)
        XCTAssertEqual(first.text, script.text)
        XCTAssertEqual(first.mapURL, script.mapURL)
        XCTAssertEqual(first.mapText.flatMap(DeveloperSourceMap.json)?["sources"] as? [String], ["original.js"])
        XCTAssertEqual(loaded.timings.count, timings.count)
        let plain = try DeveloperPerformanceTrace.export(timings)
        XCTAssertNil(try DeveloperPerformanceTrace.recording(from: plain).scripts)
    }

    func testSpeedIndexStartsAtFirstPaint() {
        let early = SpeedIndex.histogram(rgba: [255, 0, 0, 255])
        let final = SpeedIndex.histogram(rgba: [255, 0, 0, 255, 0, 0, 255, 255])
        let film: [(ms: Double, histogram: [Int])] = [(20, early), (100, final)]
        XCTAssertEqual(SpeedIndex.speedIndex(film, fcp: 50, end: 120) ?? -1, 75, accuracy: 0.001)
        XCTAssertNil(SpeedIndex.speedIndex(film, fcp: 121, end: 120))
    }
}

@MainActor
final class TestHost: NSObject, EdenDevToolsHost {
    let isolatedWorld = WKContentWorld.defaultClient
    let defaults: UserDefaults = DevMemoryDefaults()
    weak var privatePage: WKWebView?

    func isPrivate(_ webView: WKWebView) -> Bool { webView === privatePage }
    func ephemeralSession() -> URLSession { URLSession(configuration: .ephemeral) }
    func keepAwake(_ on: Bool, webView: WKWebView) {}
    func openURL(_ url: URL) {}
    func setting(forKey key: String) -> Any? { defaults.object(forKey: key) }
    func setSetting(_ value: Any?, forKey key: String) { defaults.set(value, forKey: key) }
    var onRearm: ((WKWebView) -> Void)?
    func rearm(_ webView: WKWebView) { onRearm?(webView) }
    func invalidate() {}
}
