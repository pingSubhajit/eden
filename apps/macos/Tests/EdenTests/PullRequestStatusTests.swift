import EdenCore
import SwiftUI
import WebKit
import XCTest
@testable import Eden

@MainActor
final class PullRequestStatusTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "pull-request-status-\(getpid())", 1)
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
    }

    private let base = "https://github.com/owner/Repo/pull/42"

    // Keep the browser's ordinary favicon lookup local to the fixture too.
    private let icon = """
    <link rel="icon" href="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=">
    """

    func testOnlyGitHubPullRequestViewsShareAnIdentity() {
        for suffix in ["", "/", "/commits", "/files/", "/changes", "/checks",
                       "/commits/031fd42128dadb663dc394d10e2788d057d1b79f", "?w=1#discussion"] {
            XCTAssertEqual(PullRequestStatus.path(for: URL(string: base + suffix)), "/owner/repo/pull/42")
        }
        for url in ["http://github.com/a/b/pull/1", "https://github.com.example/a/b/pull/1",
                    "https://github.com:8443/a/b/pull/1", "https://person@github.com/a/b/pull/1",
                    "https://gist.github.com/a/b/pull/1", "https://github.com/a/b/issues/42",
                    "https://github.com/a/b", "https://github.com/login", "https://github.com/a/b/pull/new",
                    "https://github.com/a/b/pull/0", base + ".diff", base + "/unrelated",
                    "https://github.com/a/b%2Fpull/42", "https://github.com/a/b/pull//42"] {
            XCTAssertNil(PullRequestStatus.path(for: URL(string: url)), url)
        }
    }

    private func header(_ status: String, path: String = "/owner/Repo/pull/42") -> String {
        """
        <div data-telemetry-action="pull_requests.header.region">
          <a data-telemetry-action="pull_requests.navigation.conversation" href="\(path)">Conversation</a>
          <div data-component="PageHeader.Description"><span data-component="StateLabel" data-status="\(status)"></span></div>
        </div>
        """
    }

    func testHeaderStatesAndUnknownPages() async throws {
        let web = WKWebView()
        let url = try XCTUnwrap(URL(string: base))
        web.loadSimulatedRequest(URLRequest(url: url), responseHTML: "<title>Merged</title><body></body>")
        try await until { web.url == url && !web.isLoading }
        let filesHeader = """
        <div id="pull-state" data-url="/owner/Repo/pull/42/partials/state">
          <span class="State" title="Status: Merged"></span>
        </div>
        """
        let cases: [(String, PullRequestStatus?)] = [
            (header("pullOpened"), .open), (header("draft"), .draft),
            (header("pullMerged"), .merged), (header("pullClosed"), .closed),
            (filesHeader, .merged), (header("approved"), nil),
            (header("pullMerged", path: "/other/Repo/pull/42"), nil),
            (filesHeader.replacingOccurrences(of: "/42/", with: "/43/"), nil),
            ("<form>Sign in</form>", nil),
            ("<article><span data-component='StateLabel' data-status='pullMerged'>Merged</span></article>", nil),
        ]
        for (html, expected) in cases {
            _ = try await web.callAsyncJavaScript("document.body.innerHTML = html", arguments: ["html": html],
                                                  in: nil, contentWorld: .page)
            let value = try await web.callAsyncJavaScript(PullRequestStatus.readHeader,
                                                          arguments: ["path": "/owner/repo/pull/42"],
                                                          in: nil, contentWorld: Web.world)
            XCTAssertEqual(value as? String, expected?.rawValue, html)
        }
    }

    func testInPageNavigationAndSwitchInvalidatePendingReads() async throws {
        let prefs = Shared.prefs
        let saved = prefs.showsPullRequestStatus
        let stored = Store.settings.object(forKey: "tabs.pullRequestStatus")
        prefs.showsPullRequestStatus = false
        defer {
            prefs.showsPullRequestStatus = saved
            Store.settings.set(stored, forKey: "tabs.pullRequestStatus")
        }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = browser.freshBlankTab()
        let web = tab.web
        let url = try XCTUnwrap(URL(string: base))
        web.loadSimulatedRequest(URLRequest(url: url), responseHTML: icon + header("pullOpened"))
        try await until { tab.committed == url && !web.isLoading }
        XCTAssertNil(tab.pullRequestStatus)
        prefs.showsPullRequestStatus = true
        try await until { tab.pullRequestStatus == .open }

        // A merge or reopening can update the header in place. The
        // replacement can also remove the header altogether.
        _ = try await web.evaluateJavaScript("document.querySelector('[data-status]').dataset.status = 'pullMerged'")
        try await until { tab.pullRequestStatus == .merged }
        _ = try await web.evaluateJavaScript("document.body.replaceChildren()")
        try await until { tab.pullRequestStatus == nil }
        _ = try await web.callAsyncJavaScript("document.body.innerHTML = html", arguments: ["html": header("pullOpened")],
                                              in: nil, contentWorld: .page)
        try await until { tab.pullRequestStatus == .open }

        // The old header still says open when the URL changes to another PR.
        _ = try await web.evaluateJavaScript("history.pushState({}, '', '43/commits')")
        try await until { tab.address?.path.hasSuffix("/43/commits") == true && tab.pullRequestStatus == nil }
        _ = try await web.evaluateJavaScript("document.readyState")
        XCTAssertNil(tab.pullRequestStatus)
        let next = header("draft", path: "/owner/Repo/pull/43")
        _ = try await web.callAsyncJavaScript("document.body.innerHTML = html", arguments: ["html": next],
                                              in: nil, contentWorld: .page)
        try await until { tab.pullRequestStatus == .draft }
        _ = try await web.evaluateJavaScript("history.pushState({}, '', 'files')")
        try await until { tab.address?.path.hasSuffix("/43/files") == true && tab.pullRequestStatus == .draft }

        // The tab's address goes away and comes back on the same main-actor
        // turn. hold() leaves the WebKit document in place, so even its URL
        // and header match when the outstanding read finally answers.
        let files = try XCTUnwrap(tab.address)
        tab.readPullRequestStatus(enabled: true)
        let issue = try XCTUnwrap(URL(string: "https://github.com/owner/Repo/issues/43"))
        tab.hold(issue)
        tab.hold(files)
        _ = try await web.evaluateJavaScript("document.readyState")
        XCTAssertNil(tab.pullRequestStatus)

        web.loadSimulatedRequest(URLRequest(url: issue), responseHTML: icon + "<title>Issue</title>")
        try await until { tab.address == issue && tab.committed == issue && !web.isLoading }
        XCTAssertNil(tab.pullRequestStatus)

        web.loadSimulatedRequest(URLRequest(url: url), responseHTML: icon + header("pullClosed"))
        try await until { tab.pullRequestStatus == .closed }
        web.loadSimulatedRequest(URLRequest(url: url), responseHTML: icon + header("pullMerged"))
        try await until { tab.pullRequestStatus == .merged }
        tab.readPullRequestStatus(enabled: true)
        prefs.showsPullRequestStatus = false
        // Round-trip to the same process so the outstanding read has answered.
        _ = try await web.evaluateJavaScript("document.readyState")
        XCTAssertNil(tab.pullRequestStatus)

        // Turning the feature off must stop the DOM observer as well as hide
        // the badge. A headerless PR makes that work observable in WebKit.
        _ = try await web.evaluateJavaScript("document.body.replaceChildren()")
        func waitingForHeader() async throws -> Bool {
            let value = try await web.callAsyncJavaScript("return typeof window.__edenCancelPRRead === 'function'",
                                                          arguments: [:], in: nil, contentWorld: Web.world)
            return try XCTUnwrap(value as? Bool)
        }
        prefs.showsPullRequestStatus = true
        let waiting = try await waitingForHeader()
        XCTAssertTrue(waiting)
        prefs.showsPullRequestStatus = false
        let afterSwitch = try await waitingForHeader()
        XCTAssertFalse(afterSwitch)
        _ = try await web.evaluateJavaScript("history.pushState({}, '', '44')")
        try await until { tab.address?.path.hasSuffix("/pull/44") == true }
        let afterNavigation = try await waitingForHeader()
        XCTAssertFalse(afterNavigation)

        // A sleeping tab keeps its address. Flipping the switch must never
        // make a new web view to read that address.
        tab.sleep(picture: nil)
        prefs.showsPullRequestStatus = true
        XCTAssertNil(tab.built)
        XCTAssertNil(tab.pullRequestStatus)
    }

    func testFailureAndSleepClearTheMark() async throws {
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = prefs.showsPullRequestStatus
        let stored = Store.settings.object(forKey: "tabs.pullRequestStatus")
        defer {
            browser.closeAll()
            prefs.showsPullRequestStatus = saved
            Store.settings.set(stored, forKey: "tabs.pullRequestStatus")
        }
        prefs.showsPullRequestStatus = true
        let tab = browser.freshBlankTab()
        let url = try XCTUnwrap(URL(string: base))
        tab.web.loadSimulatedRequest(URLRequest(url: url), responseHTML: icon + header("pullOpened"))
        try await until { tab.pullRequestStatus == .open }
        tab.failure = "Could not load the page"
        XCTAssertNil(tab.pullRequestStatus)
        tab.failure = nil
        tab.readPullRequestStatus(enabled: true)
        try await until { tab.pullRequestStatus == .open }
        tab.sleep(picture: nil)
        XCTAssertNil(tab.built)
        XCTAssertNil(tab.pullRequestStatus)
    }

    private func until(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    func testSplitRowLeavesRoomForTheNumberCrossAndOtherMarks() async throws {
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = prefs.showsPullRequestStatus
        let stored = Store.settings.object(forKey: "tabs.pullRequestStatus")
        defer {
            browser.closeAll()
            prefs.showsPullRequestStatus = saved
            Store.settings.set(stored, forKey: "tabs.pullRequestStatus")
        }
        prefs.showsPullRequestStatus = true
        let tab = browser.freshBlankTab()
        let url = try XCTUnwrap(URL(string: base))
        let html = icon + "<title>A long pull request title in the first pane</title>" + header("pullMerged")
        tab.web.loadSimulatedRequest(URLRequest(url: url), responseHTML: html)
        try await until { tab.pullRequestStatus == .merged }
        let other = browser.freshBlankTab()

        // Split pages stack in Eden. The cross keeps its place even when
        // hidden. Only the shortcut and the other marks change the fit.
        func badge(width: CGFloat, held: Bool = false) throws -> Bool {
            let pair = SplitTabItem(browser: browser, prefs: prefs, pages: [tab, other], height: 36,
                                    live: true, focusedID: tab.id, interactive: true)
                .environment(\.tabShortcutNumbers, held ? [tab.id: 1] : [:])
                .frame(width: width)
                .background(Color.white)
            return try hasMergeInk(pair, width: width, height: 72)
        }
        XCTAssertTrue(try badge(width: 140))
        XCTAssertFalse(try badge(width: 140, held: true))
        XCTAssertTrue(try badge(width: Metrics.sideMin, held: true))
        tab.muted = true
        tab.blockedPopups = [BlockedPopup(url: url)]
        tab.translation = TranslationMark(from: "fr", to: "en", phase: .done)
        XCTAssertFalse(try badge(width: Metrics.sideMin, held: true))
        XCTAssertTrue(try badge(width: Metrics.sideMax, held: true))
    }

    func testTitleMemoryAndSidebarCrossKeepTheirRoom() throws {
        func badge(_ width: CGFloat, memory: String? = nil, clearance: CGFloat = 0) throws -> Bool {
            let line = TabTitle(label: "A much longer underlying pull request title", warning: nil, size: 13,
                                colour: .black, memory: memory, pullRequestStatus: .merged, badgeClearance: clearance)
            return try hasMergeInk(line.frame(width: width, alignment: .leading), width: width)
        }
        XCTAssertFalse(try badge(45))
        XCTAssertTrue(try badge(65))
        XCTAssertFalse(try badge(65, memory: "1,250 MB"))
        XCTAssertTrue(try badge(110, memory: "1,250 MB"))
        XCTAssertFalse(try badge(75, clearance: 37))
        XCTAssertTrue(try badge(110, clearance: 37))
    }

    /// The merge mark is the only heather ink in these rows.
    private func hasMergeInk(_ view: some View, width: CGFloat, height: CGFloat = 36) throws -> Bool {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: .aqua)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if c.alphaComponent > 0.5 && c.blueComponent - c.greenComponent > 0.06
                    && c.blueComponent - c.redComponent > 0.035 { return true }
            }
        }
        return false
    }

    /// Compare the template image’s coverage with the original SVG.
    func testTabGlyphsMatchTheSmallOcticonsAtBothDisplayScales() async throws {
        let web = WKWebView()
        let icons: [(PullRequestStatus, String)] = [
            (.open, "git-pull-request"), (.draft, "git-pull-request-draft"),
            (.merged, "git-merge"), (.closed, "git-pull-request-closed"),
        ]
        for (state, name) in icons {
            let svg = try XCTUnwrap(Octicons.svg[state], name)
            for scale in [1, 2] {
                let pixels = 12 * scale
                let renderer = ImageRenderer(content: PullRequestSign(state: state))
                renderer.scale = CGFloat(scale)
                let image = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
                XCTAssertEqual(image.pixelsWide, pixels)
                XCTAssertEqual(image.pixelsHigh, pixels)
                let value = try await web.callAsyncJavaScript("""
                    const canvas = document.createElement('canvas');
                    canvas.width = canvas.height = pixels;
                    const img = new Image();
                    img.src = 'data:image/svg+xml,' + encodeURIComponent(svg.replace(
                      'width="16" height="16"', `width="${pixels}" height="${pixels}"`));
                    await img.decode();
                    const ctx = canvas.getContext('2d');
                    ctx.drawImage(img, 0, 0);
                    return Array.from(ctx.getImageData(0, 0, pixels, pixels).data.filter((_, i) => i % 4 === 3));
                    """, arguments: ["svg": svg, "pixels": pixels], in: nil, contentWorld: .page)
                let expected = try XCTUnwrap(value as? [Int])
                XCTAssertEqual(expected.count, pixels * pixels)
                var common: CGFloat = 0, total: CGFloat = 0
                for (index, alpha) in expected.enumerated() {
                    let actual = try XCTUnwrap(image.colorAt(x: index % pixels, y: index / pixels)).alphaComponent
                    let reference = CGFloat(alpha) / 255
                    common += min(actual, reference)
                    total += max(actual, reference)
                }
                // Allow for native and WebKit edge antialiasing.
                XCTAssertGreaterThan(common / total, 0.90, "\(name) at \(scale)×")
            }
        }
    }
}
