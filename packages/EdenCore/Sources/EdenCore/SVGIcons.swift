import Foundation
import WebKit

/// SVG icons, drawn where WebKit draws every SVG a page shows: in a web
/// process of its own, sandboxed, out of the app's. A site's SVG is put in
/// an <img> there (an SVG as an image runs no script and loads nothing),
/// drawn on a canvas at a tab's size and handed back as a PNG, which only
/// the PNG decoder here then reads. No SVG parser runs in Eden's process.
///
/// A small view per look, not in any window, with a store that keeps nothing
/// and page scripts off; each is let go after ten seconds without work, and
/// with it its process. What it draws is kept as the PNGs every icon is.
@MainActor
public final class SVGIcons: NSObject, WKNavigationDelegate {
    /// One for each look, since an SVG is drawn in the look of the view it's
    /// in; one view switched between them drew some icons in the other look.
    private static let light = SVGIcons(dark: false), dark = SVGIcons(dark: true)

    /// The one that draws icons for the dark look, or for the light.
    public static func drawer(dark: Bool) -> SVGIcons { dark ? self.dark : light }

    private let dark: Bool
    private init(dark: Bool) { self.dark = dark }

    /// The largest SVG drawn, in bytes. Icons are a few kilobytes.
    nonisolated static let limit = 256 * 1024
    /// Pixels a side: a tab draws 16 points at 2x, the pins grid larger.
    private static let side = 128
    /// Longer than this, the drawing is given up on, and its process with it.
    private static let patience: TimeInterval = 4

    private var web: WKWebView?
    private var loaded = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var idle: DispatchWorkItem?
    private var running = 0

    /// An SVG by what the server says it is, or by its first bytes.
    public nonisolated static func looksLikeSVG(_ data: Data, response: URLResponse?) -> Bool {
        guard data.count <= limit else { return false }
        if response?.mimeType?.lowercased() == "image/svg+xml" { return true }
        let head = String(decoding: data.prefix(1024), as: UTF8.self).lowercased()
        return head.contains("<svg")
    }

    /// The SVG drawn into a square PNG, or nil if it can't be.
    public func png(from data: Data) async -> Data? {
        guard data.count <= SVGIcons.limit, let web = await view() else { return nil }
        idle?.cancel()
        running += 1
        defer {
            running -= 1
            letGoLater()
        }
        let source = "data:image/svg+xml;base64," + data.base64EncodedString()
        let prefix = "data:image/png;base64,"
        return await withCheckedContinuation { (answer: CheckedContinuation<Data?, Never>) in
            var done = false
            func finish(_ png: Data?) {
                guard !done else { return }
                done = true
                answer.resume(returning: png)
            }
            web.callAsyncJavaScript(SVGIcons.draw, arguments: ["src": source, "side": SVGIcons.side, "dark": dark],
                                    in: nil, in: .defaultClient) { result in
                guard case .success(let value) = result, let text = value as? String, text.hasPrefix(prefix),
                      text.utf8.count < 2_000_000
                else { return finish(nil) }
                finish(Data(base64Encoded: String(text.dropFirst(prefix.count))))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + SVGIcons.patience) { [weak self] in
                guard !done else { return }
                finish(nil)
                self?.letGo()
            }
        }
    }

    /// The image is decoded and drawn in the web process; only the PNG it
    /// makes comes back. Kept to its proportions, centred in the square.
    /// An SVG takes its look from its <img> as it loads: detached, or not yet
    /// laid out, it is drawn light whatever the view's look, and kept so.
    /// A view made while Eden was the other look takes on its own after
    /// a while on some Macs (#917): nothing is drawn before it has.
    private static let draw = """
    while (matchMedia('(prefers-color-scheme: dark)').matches !== dark) await new Promise(wait => setTimeout(wait, 20));
    const img = new Image();
    document.body.append(img);
    img.offsetWidth;
    img.src = src;
    await img.decode();
    const w = img.naturalWidth || side, h = img.naturalHeight || side;
    const scale = Math.min(side / w, side / h);
    const canvas = document.createElement('canvas');
    canvas.width = side; canvas.height = side;
    canvas.getContext('2d').drawImage(img, (side - w * scale) / 2, (side - h * scale) / 2, w * scale, h * scale);
    return canvas.toDataURL('image/png');
    """

    private func view() async -> WKWebView? {
        if let web, loaded { return web }
        if web == nil {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            config.defaultWebpagePreferences.allowsContentJavaScript = false
            config.mediaTypesRequiringUserActionForPlayback = .all
            let made = WKWebView(frame: CGRect(x: 0, y: 0, width: 16, height: 16), configuration: config)
            #if os(iOS)
            made.overrideUserInterfaceStyle = dark ? .dark : .light
            // In no window, it would never be told of it otherwise.
            made.updateTraitsIfNeeded()
            #else
            made.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            #endif
            made.navigationDelegate = self
            web = made
            loaded = false
            // Nothing can be loaded into it but data: images.
            made.loadHTMLString(
                "<!doctype html><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; img-src data:\">",
                baseURL: nil)
        }
        await withCheckedContinuation { waiting.append($0) }
        return loaded ? web : nil
    }

    private func ready(_ ok: Bool) {
        loaded = ok
        let all = waiting
        waiting.removeAll()
        all.forEach { $0.resume() }
    }

    private func letGoLater() {
        idle?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.running == 0 else { return }
            self.letGo()
        }
        idle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }

    private func letGo() {
        idle?.cancel()
        idle = nil
        web?.navigationDelegate = nil
        web?.stopLoading()
        web = nil
        ready(false)
    }

    // MARK: - WKNavigationDelegate

    public func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // Only the empty page it starts on; never a site.
        decisionHandler(action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === web else { return }
        ready(true)
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === web else { return }
        letGo()
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === web else { return }
        letGo()
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === web else { return }
        letGo()
    }
}
