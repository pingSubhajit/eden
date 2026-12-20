import AppKit
import EdenPluginAPI
import SwiftUI
import WebKit

// Developer Tools Lite: what Web Inspector doesn't have, as a package
// Eden includes (Settings › About › Developer). Three tools,
// each on the tab in front, from View › Developer:
//   - Lighthouse: performance, accessibility, best practices and SEO audits,
//     Lighthouse's categories and scoring over the package's own checks
//     (Lighthouse.swift);
//   - Recorder: a flow recorded, replayed and exported (Recorder.swift);
//   - Device Toolbar: the page at a phone's size, with sensors and
//     rendering emulated (DeviceToolbar.swift).
// Web Inspector stays the inspector; nothing here touches it.
//
// What a page can see of it, and what it can't:
//   - Every script runs in the package's own content world (the host's
//     isolatedWorld), never the page's: the page sees none of their
//     variables, can't replace what they call, and can't reach their
//     message handler. Scripts go into a tab only while a tool that needs
//     them is open on it, and come out when it closes. The one handler (the
//     recorder's) is on that world alone, for the main frame, and only while
//     recording; each message is checked.
//   - The one exception is a sensor override (a location or an orientation
//     you set): the page's own functions are what answer it, so a small
//     script with your values written into it stands in the page's world,
//     only on that tab and only while the override is set. It has no
//     globals, no handler and no way back.
//   - Nothing goes through WebKit's private inspector: the tools are page
//     scripts and WKWebView's public calls.
//   - Nothing is kept but the choices made in the tools (form factor,
//     device), in the profile through the host, and not even those from a
//     private tab. Reports and recordings live with the tab, and go to a file
//     only through a save panel.

/// The package's principal class (Info.plist NSPrincipalClass).
@objc(EdenDevToolsLite)
@MainActor
public final class LitePlugin: NSObject, EdenDevToolsPlugin, DevToolsOwner {
    public static var apiVersion: Int { EdenDevToolsAPI.version }

    private(set) var host: EdenDevToolsHost?
    /// Each tab with a tool open on it.
    private var sessions: [ObjectIdentifier: DevToolsSession] = [:]
    private var docks: [ObjectIdentifier: NSView] = [:]
    private var bars: [ObjectIdentifier: NSView] = [:]

    override public required init() { super.init() }

    public func start(host: EdenDevToolsHost) {
        self.host = host
    }

    public func shutdown() {
        for session in sessions.values {
            session.end()
            if let web = session.web { host?.rearm(web); host?.keepAwake(false, webView: web) }
        }
        sessions.removeAll()
        docks.removeAll()
        bars.removeAll()
        host?.invalidate()
    }

    var world: WKContentWorld { host?.isolatedWorld ?? .defaultClient }

    public func menuItems() -> [[String: String]] {
        DevTool.allCases.map { ["id": $0.rawValue, "title": $0.title] }
    }

    func session(_ web: WKWebView) -> DevToolsSession? { sessions[ObjectIdentifier(web)] }

    public func open(_ item: String, webView: WKWebView) {
        guard accepts(webView), let tool = DevTool(rawValue: item) else { return }
        let session = sessions[ObjectIdentifier(webView)] ?? {
            let made = DevToolsSession(web: webView, plugin: self)
            sessions[ObjectIdentifier(webView)] = made
            host?.keepAwake(true, webView: webView)
            return made
        }()
        switch tool {
        case .device: session.device.on.toggle()
        case .lighthouse, .recorder: session.panel = session.panel == tool ? nil : tool
        }
        if session.idle { close(webView: webView) }
        host?.invalidate()
    }

    public func close(webView: WKWebView) {
        let id = ObjectIdentifier(webView)
        guard let session = sessions.removeValue(forKey: id) else { return }
        session.end()
        docks[id] = nil
        bars[id] = nil
        host?.rearm(webView)
        host?.keepAwake(false, webView: webView)
        host?.invalidate()
    }

    func toolsIdle(webView: WKWebView) { close(webView: webView) }

    public func isOpen(webView: WKWebView) -> Bool { sessions[ObjectIdentifier(webView)] != nil }

    public func inspecting(webView: WKWebView) -> Bool { false }

    public func whenReleased(webView: WKWebView, then: @escaping @MainActor () -> Void) { then() }

    public func keyDown(_ event: NSEvent, webView: WKWebView) -> Bool { false }

    public func inspect(at point: NSPoint, webView: WKWebView) -> Bool { false }

    public func dockPlacement(webView: WKWebView) -> [String: Any]? { nil }

    public func setDockSize(_ size: Double, webView: WKWebView) {}

    public func dockView(webView: WKWebView) -> NSView? {
        let id = ObjectIdentifier(webView)
        guard let session = sessions[id], session.panel != nil else { return nil }
        if let made = docks[id] { return made }
        let view = NSHostingView(rootView: DevToolsDock(session: session) { [weak self] in self?.close(webView: webView) })
        docks[id] = view
        return view
    }

    public func barView(webView: WKWebView) -> NSView? {
        let id = ObjectIdentifier(webView)
        guard let session = sessions[id], session.device.on else { return nil }
        if let made = bars[id] { return made }
        let view = NSHostingView(rootView: DeviceBar(device: session.device))
        bars[id] = view
        return view
    }

    public func viewportSize(webView: WKWebView) -> NSValue? {
        guard let device = sessions[ObjectIdentifier(webView)]?.device, device.on else { return nil }
        return NSValue(size: device.size)
    }

    public func scripts(webView: WKWebView) -> [WKUserScript] {
        sessions[ObjectIdentifier(webView)]?.scripts() ?? []
    }

    public func didReceiveResponse(_ response: URLResponse, webView: WKWebView) {
        sessions[ObjectIdentifier(webView)]?.response = response as? HTTPURLResponse
    }

    public func tabWillUnload(webView: WKWebView) {
        let id = ObjectIdentifier(webView)
        guard let session = sessions.removeValue(forKey: id) else { return }
        session.end(quietly: true)
        docks[id] = nil
        bars[id] = nil
        host?.invalidate()
    }
}
