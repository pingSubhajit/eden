import AppKit
import EdenCore
import WebKit
import XCTest
@testable import Eden

@MainActor
final class GlassPanesTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "glass-panes-\(getpid())", 1)
        super.setUp()
    }

    private func window() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: 0, width: 1000, height: 700),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    func testWholeBlurFollowsTheViewsSize() throws {
        let window = window()
        defer { window.close() }
        let glass = GlassPanes(frame: .zero)
        window.contentView?.addSubview(glass)

        glass.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        glass.layoutSubtreeIfNeeded()
        let first = try XCTUnwrap(glass.subviews.first as? NSVisualEffectView)
        XCTAssertEqual(first.blendingMode, .behindWindow)
        XCTAssertEqual(first.state, .active)
        XCTAssertNil(glass.hole)
        XCTAssertEqual(first.frame, glass.bounds, "the blur fills the window before the settling delay")
        glass.frame.size = NSSize(width: 1000, height: 700)
        glass.layoutSubtreeIfNeeded()
        XCTAssertEqual(first.frame, glass.bounds)
        XCTAssertNil(glass.hitTest(.zero))
    }

    func testOnlyASingleSolidPageCanCoverTheHole() throws {
        let window = window()
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView)
        content.wantsLayer = true
        let glass = GlassPanes(frame: content.bounds)
        glass.wantsLayer = true
        content.addSubview(glass)
        let stage = StageView(frame: content.bounds.insetBy(dx: 30, dy: 30))
        stage.corner = Metrics.cardRadius
        content.addSubview(stage)
        let page = PageView(frame: .zero, configuration: WKWebViewConfiguration())
        stage.show(page)
        content.layoutSubtreeIfNeeded()
        XCTAssertNotNil(GlassPanes.opaquePage(in: window, under: glass))
        stage.show(page, transparent: true)
        XCTAssertNil(GlassPanes.opaquePage(in: window, under: glass))
        stage.show(page)
        let second = StageView(frame: stage.frame)
        content.addSubview(second)
        XCTAssertNil(GlassPanes.opaquePage(in: window, under: glass))
        second.removeFromSuperview()
        stage.show(nil)
        XCTAssertNil(GlassPanes.opaquePage(in: window, under: glass))
    }

    func testOnlyInkThatDisagreesWithTheWindowNeedsPaper() {
        XCTAssertNil(StageView.glassPaper(lightInk: true, dark: true))
        XCTAssertNil(StageView.glassPaper(lightInk: false, dark: false))
        XCTAssertEqual(StageView.glassPaper(lightInk: true, dark: false)?.whiteComponent, 0)
        XCTAssertEqual(StageView.glassPaper(lightInk: false, dark: true)?.whiteComponent, 1)
    }

    @available(macOS 15, *)
    func testDarkeningOnlyClearsThePageGround() async throws {
        let page = WKWebView()
        page.loadHTMLString("""
            <style>html, body, header { background-color: white } header { position: fixed }</style>
            <header>Header</header><div style="background: white">Menu</div>
            """, baseURL: nil)
        let deadline = ContinuousClock.now + .seconds(5)
        while page.isLoading && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        let result = try await page.evaluateJavaScript("""
            (() => {
                const paint = (\(DuskColours.engine))(document, []);
                paint.start();
                paint.show(true);
                const pen = document.createElement('canvas').getContext('2d');
                function alpha(selector) {
                    pen.clearRect(0, 0, 1, 1);
                    pen.fillStyle = getComputedStyle(document.querySelector(selector)).backgroundColor;
                    pen.fillRect(0, 0, 1, 1);
                    return pen.getImageData(0, 0, 1, 1).data[3];
                }
                paint.glass(true);
                const layers = ['html', 'body', 'header', 'div'].map(alpha);
                paint.glass(false);
                return layers.concat(alpha('body'));
            })()
            """)
        XCTAssertEqual(result as? [Int], [0, 0, 255, 255, 255])
    }

    func testPageTakesItsGroundBackOutsideTheGlassStage() throws {
        let window = window()
        defer { window.close() }
        let stage = StageView(frame: CGRect(x: 0, y: 0, width: 600, height: 400))
        window.contentView?.addSubview(stage)
        let page = PageView(frame: .zero, configuration: WKWebViewConfiguration())
        try XCTSkipUnless(page.responds(to: NSSelectorFromString("_setDrawsBackground:")))
        stage.show(page)
        XCTAssertFalse(page.onGlass)
        stage.show(page, transparent: true)
        XCTAssertTrue(page.onGlass)
        XCTAssertEqual(page.underPageBackgroundColor.alphaComponent, 0)
        page.duskGround = Dusk.underPage
        stage.appearance = NSAppearance(named: .aqua)
        page.refreshGlassPaper()
        XCTAssertEqual(stage.layer?.backgroundColor, StageView.glassPaper(lightInk: true, dark: false)?.cgColor)
        stage.appearance = NSAppearance(named: .darkAqua)
        page.refreshGlassPaper()
        XCTAssertNil(stage.layer?.backgroundColor)

        // WebKit can round a colour to eight bits on the way back.
        func checkGround() throws {
            let color = try XCTUnwrap(page.underPageBackgroundColor.usingColorSpace(.sRGB))
            XCTAssertEqual(color.redComponent, Dusk.underPage.redComponent, accuracy: 1.0 / 255)
            XCTAssertEqual(color.greenComponent, Dusk.underPage.greenComponent, accuracy: 1.0 / 255)
            XCTAssertEqual(color.blueComponent, Dusk.underPage.blueComponent, accuracy: 1.0 / 255)
            XCTAssertEqual(color.alphaComponent, 1)
        }
        stage.show(page)
        try checkGround()
        stage.show(page, transparent: true)
        page.removeFromSuperview()
        XCTAssertFalse(page.onGlass)
        try checkGround()
    }

    func testKeptPageGetsItsPaperBackWhenSelectedAgain() throws {
        let window = window()
        defer { window.close() }
        let stage = StageView(frame: CGRect(x: 0, y: 0, width: 600, height: 400))
        window.contentView?.addSubview(stage)
        stage.appearance = NSAppearance(named: .aqua)
        let page = PageView(frame: .zero, configuration: WKWebViewConfiguration())
        try XCTSkipUnless(page.responds(to: NSSelectorFromString("_setDrawsBackground:")))
        page.duskGround = Dusk.underPage
        stage.show(page, transparent: true)
        let paper = try XCTUnwrap(stage.layer?.backgroundColor)

        // Keep the page in the window, as for a call or a floating video.
        stage.keep(page)
        stage.show(PageView(frame: .zero, configuration: WKWebViewConfiguration()), transparent: true)
        XCTAssertTrue(page.superview === stage)
        XCTAssertEqual(page.alphaValue, 0)
        XCTAssertNil(stage.layer?.backgroundColor)

        stage.show(page, transparent: true)
        XCTAssertTrue(page.onGlass)
        XCTAssertEqual(page.alphaValue, 1)
        XCTAssertEqual(stage.layer?.backgroundColor, paper)
    }

    func testSplitKeepsItsSlotsAndToolbarWhenGlassChanges() throws {
        let window = window()
        defer { window.close() }
        let stage = PaneStage(frame: CGRect(x: 0, y: 0, width: 1000, height: 600))
        window.contentView?.addSubview(stage)
        stage.corner = Metrics.cardRadius
        stage.paneHead = PaneToolbar.height
        let left = Tab(bench: true), right = Tab(bench: true)
        let blank = try XCTUnwrap(URL(string: "about:blank"))
        left.go(to: blank)
        right.go(to: blank)
        stage.show([left, right], split: TabSplit(left: left.id, right: right.id), focused: right.id)
        stage.layoutSubtreeIfNeeded()
        let slots = stage.subviews.compactMap { $0 as? StageView }
        XCTAssertEqual(slots.count, 2)
        XCTAssertTrue(slots.allSatisfy { $0.frame.minY == PaneToolbar.height })
        let frames = slots.map(\.frame)
        stage.transparent = true
        stage.layoutSubtreeIfNeeded()
        XCTAssertTrue(slots.allSatisfy { $0.transparent && $0.layer?.borderWidth == 0 })
        if left.web.responds(to: NSSelectorFromString("_setDrawsBackground:")) {
            XCTAssertTrue(left.web.onGlass)
            XCTAssertTrue(right.web.onGlass)
        }
        XCTAssertEqual(slots.map(\.frame), frames)
        XCTAssertEqual(stage.dividerFrames.count, 1)
        stage.corner = 0
        stage.layoutSubtreeIfNeeded()
        XCTAssertEqual(stage.layer?.backgroundColor?.alpha, 0)
        stage.transparent = false
        stage.layoutSubtreeIfNeeded()
        XCTAssertEqual(stage.layer?.backgroundColor?.alpha, 1)
        XCTAssertTrue(slots.allSatisfy { !$0.transparent })
        XCTAssertFalse(left.web.onGlass)
        XCTAssertFalse(right.web.onGlass)
    }
}
