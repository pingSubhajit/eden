import AppKit
import Carbon.HIToolbox
import WebKit
import XCTest
@testable import Eden

/// Secure Event Input stayed on in Eden when a page with a password field
/// holding the keys was hidden, taken out of the window or left in a window
/// off screen. The keys taken from such a page, what may rightly hold Secure
/// Event Input, and this app's own count given back. Nothing is shown.
@MainActor
final class SecureInputReleaseTests: XCTestCase {
    override class func setUp() {
        if ProcessInfo.processInfo.environment["EDEN_PROBE"] == nil {
            setenv("EDEN_PROBE", "secure-input-\(getpid())", 1)
        }
        super.setUp()
    }

    private final class MockKeyWindow: NSWindow {
        var fakeVisible = true
        var fakeMiniaturized = false

        override var isVisible: Bool { fakeVisible }
        override var isMiniaturized: Bool { fakeMiniaturized }
        override var canBecomeKey: Bool { true }
    }

    private func makeWindow() -> MockKeyWindow {
        let window = MockKeyWindow(
            contentRect: NSRect(x: -30000, y: -30000, width: 640, height: 360),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        return window
    }

    func testResignClearsFirstResponderForViewAndDescendants() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let window = makeWindow()
        defer { window.close() }

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        let child = NSTextField(frame: NSRect(x: 10, y: 10, width: 120, height: 24))
        let sibling = NSTextField(frame: NSRect(x: 10, y: 50, width: 120, height: 24))
        container.addSubview(child)
        window.contentView?.addSubview(container)
        window.contentView?.addSubview(sibling)

        // Direct or descendant responder inside `container` is resigned.
        XCTAssertTrue(window.makeFirstResponder(child))
        SecureInput.resign(container)
        XCTAssertTrue(window.firstResponder === window)

        // An unrelated sibling keeps focus untouched.
        XCTAssertTrue(window.makeFirstResponder(sibling))
        SecureInput.resign(container)
        XCTAssertFalse(window.firstResponder === window)
    }

    func testMayNeedSecureInputDistinguishesActiveSecureResponders() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let window = makeWindow()
        defer { window.close() }

        let secure = NSSecureTextField(frame: NSRect(x: 10, y: 10, width: 150, height: 24))
        let plain = NSTextField(frame: NSRect(x: 10, y: 44, width: 150, height: 24))
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: NSRect(x: 0, y: 80, width: 300, height: 200), configuration: config)
        window.contentView?.addSubview(secure)
        window.contentView?.addSubview(plain)
        window.contentView?.addSubview(web)

        // Focused secure text field in a visible active key window needs Secure Input.
        XCTAssertTrue(window.makeFirstResponder(secure))
        XCTAssertTrue(SecureInput.mayNeedSecureInput(appActive: true, keyWindow: window))
        // With Eden behind, a native field never needs it.
        XCTAssertFalse(SecureInput.mayNeedSecureInput(appActive: false, keyWindow: window))
        // Minimised or non-visible window never needs Secure Input.
        window.fakeMiniaturized = true
        XCTAssertFalse(SecureInput.mayNeedSecureInput(appActive: true, keyWindow: window))
        window.fakeMiniaturized = false
        window.fakeVisible = false
        XCTAssertFalse(SecureInput.mayNeedSecureInput(appActive: true, keyWindow: window))
        window.fakeVisible = true

        // Plain text field does not need Secure Input.
        XCTAssertTrue(window.makeFirstResponder(plain))
        XCTAssertFalse(SecureInput.mayNeedSecureInput(appActive: true, keyWindow: window))

        // Any web view with the keys in the key window may hold Secure Event
        // Input, even unseen (the stage puts a page that hasn't drawn yet in
        // at no opacity just as a tab switch asks for a release). Once its
        // keys are taken, the count may be given back.
        XCTAssertTrue(window.makeFirstResponder(web))
        XCTAssertTrue(SecureInput.mayNeedSecureInput(appActive: true, keyWindow: window))
        web.alphaValue = 0
        XCTAssertTrue(SecureInput.mayNeedSecureInput(appActive: true, keyWindow: window))
        SecureInput.resign(web)
        XCTAssertFalse(SecureInput.mayNeedSecureInput(appActive: true, keyWindow: window))
    }

    /// The floating video's window can be key while Eden is in the
    /// background: a web view with the keys there still counts, while a
    /// native password field counts only with Eden in front.
    func testWebViewInKeyWindowCountsWhileEdenIsInactive() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let window = makeWindow()
        defer { window.close() }

        let secure = NSSecureTextField(frame: NSRect(x: 10, y: 10, width: 150, height: 24))
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: NSRect(x: 0, y: 80, width: 300, height: 200), configuration: config)
        let inner = NSView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        web.addSubview(inner)
        window.contentView?.addSubview(secure)
        window.contentView?.addSubview(web)

        XCTAssertTrue(window.makeFirstResponder(web))
        XCTAssertTrue(SecureInput.mayNeedSecureInput(appActive: false, keyWindow: window))
        XCTAssertEqual(SecureInput.releaseIfUnfocused(appActive: false, keyWindow: window), 0)

        // A responder inside the web view counts the same.
        if window.makeFirstResponder(inner) {
            XCTAssertTrue(SecureInput.mayNeedSecureInput(appActive: false, keyWindow: window))
        }

        // Still never in a hidden or minimised window.
        XCTAssertTrue(window.makeFirstResponder(web))
        window.fakeVisible = false
        XCTAssertFalse(SecureInput.mayNeedSecureInput(appActive: false, keyWindow: window))
        window.fakeVisible = true
        window.fakeMiniaturized = true
        XCTAssertFalse(SecureInput.mayNeedSecureInput(appActive: false, keyWindow: window))
        window.fakeMiniaturized = false

        // The native secure field keeps the active-app check.
        XCTAssertTrue(window.makeFirstResponder(secure))
        XCTAssertFalse(SecureInput.mayNeedSecureInput(appActive: false, keyWindow: window))
        XCTAssertTrue(SecureInput.mayNeedSecureInput(appActive: true, keyWindow: window))
    }

    func testReleaseIfUnfocusedDrainsLeakedCarbonSecureInput() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let window = makeWindow()
        defer {
            _ = SecureInput.drain()
            window.close()
        }

        let secure = NSSecureTextField(frame: NSRect(x: 10, y: 10, width: 150, height: 24))
        window.contentView?.addSubview(secure)
        XCTAssertTrue(window.makeFirstResponder(secure))

        // Simulate a leaked EnableSecureEventInput count owned by this process.
        XCTAssertEqual(EnableSecureEventInput(), noErr)
        XCTAssertTrue(IsSecureEventInputEnabled())

        // While active and focused in a visible secure field, nothing is released.
        XCTAssertEqual(SecureInput.releaseIfUnfocused(appActive: true, keyWindow: window), 0)
        XCTAssertTrue(IsSecureEventInputEnabled())

        // Once inactive, our process's leaked count is drained cleanly.
        let released = SecureInput.releaseIfUnfocused(appActive: false, keyWindow: window)
        XCTAssertGreaterThanOrEqual(released, 1)
        // This process now holds zero Secure Event Input references.
        XCTAssertNotEqual(DisableSecureEventInput(), noErr)
    }

    func testStageViewResignsFirstResponderWhenDetachingOrPartingWebView() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let window = makeWindow()
        defer { window.close() }

        let stage = StageView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        window.contentView = stage

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let first = Tab(configuration: config)
        let second = Tab(configuration: config)
        defer {
            first.close()
            second.close()
        }
        let firstWeb = first.web
        let secondWeb = second.web

        // Detaching a focused web view resigns its first responder first.
        stage.show(firstWeb)
        XCTAssertTrue(window.makeFirstResponder(firstWeb))
        stage.show(secondWeb)
        XCTAssertFalse(window.firstResponder === firstWeb)

        // Keeping a parting web view unseen (alpha 0) also resigns its first responder.
        stage.show(firstWeb)
        XCTAssertTrue(window.makeFirstResponder(firstWeb))
        stage.keep(firstWeb)
        stage.show(secondWeb)
        XCTAssertEqual(firstWeb.alphaValue, 0)
        XCTAssertFalse(window.firstResponder === firstWeb)
    }
}
