import Foundation
import WebKit

/// Ordinary tabs, readable offline. Only these four documents exist under
/// this scheme. No file paths, script, or network requests.
public enum FieldGuide: String, CaseIterable, Sendable {
    case column, field, train, devices

    public static let scheme = "eden-guide"
    public var url: URL? { URL(string: "\(Self.scheme)://\(rawValue)/") }
    public init?(url: URL) {
        guard let host = url.host(), let page = Self(rawValue: host), page.url == url else { return nil }
        self = page
    }

    public var title: String {
        switch self {
        case .column: return "A column of tabs"
        case .field: return "One field, three uses"
        case .train: return "Eden on the train"
        case .devices: return "Tabs that follow you"
        }
    }

    /// The words for iPhone and iPad hold in both of the app's layouts, the
    /// bar at the bottom and the sidebar. The page can't tell which it is
    /// in: beside the sidebar it can be narrower than without one, and either
    /// can take the other's place while it is open.
    private var chapter: (art: String, story: String, action: String, tip: String) {
        switch self {
        case .column:
            return ("garden", "The train stops just outside the gardens. Keep the map open beside the timetable. Both names stay in sight, even when the list grows.",
                    "Look in the sidebar. Hover over “One field, three uses” to see a preview, then click to switch tabs.",
                    "Right-click a tab to pin a page you visit often, or group pages from the same trip.")
        case .field:
            return ("field", "A blue streak crosses the water. Was it a kingfisher? The same field that takes you to a site can find a bird, or a tab you left open.",
                    "Press ⌘T and type “column”. Choose the open tab called “A column of tabs” to go back.",
                    "Try ⌘T again with a web address or a search like “kingfisher call”. Press Return to go.")
        case .train:
            return ("commute", "The city slips away. You have the window seat, a few stops to go and two pages open in Eden.",
                    "If the address bar is at the bottom, swipe across it to turn to “Tabs that follow you”. Swipe the other way to come back. If your tabs are in a sidebar, tap the page’s name there.",
                    "Open the tab overview or the sidebar to see all your pages at once. Close these two whenever you’re ready.")
        case .devices:
            return ("field", "The train pulls in just as you reach the good part. Leave a web page open here and pick it up on your Mac.",
                    "Open an article and scroll a little. On your Mac, open a new tab in Eden and choose the page you left here.",
                    "Use the same Apple Account with iCloud sync on in Eden. Private tabs and these guide pages stay on this device.")
        }
    }

    /// Sizes are in rem, and on iPhone and iPad the root's is the system's
    /// own, so the guide is as large as the reader has asked for. The Mac has
    /// no such size, and keeps 17 pixels. The heading and the line over the
    /// picture stop at a share of the page's width, so a word still fits it.
    func document(in bundle: Bundle = .main) -> Data {
        let (art, story, action, tip) = chapter
        let image = bundle.url(forResource: art, withExtension: "svg", subdirectory: "FirstPages")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let number = self == .column || self == .train ? "01" : "02"
        return Data("""
        <!doctype html><html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
        <title>\(title)</title>
        <style>
        html{font-size:17px}
        @supports(-webkit-touch-callout:none){html{font:-apple-system-body}}
        body{margin:0;background:#fbf9f1;color:#131414;font:clamp(1rem,2vw,1.06rem)/1.5 Georgia,serif;overflow-wrap:break-word}
        main{max-width:580px;margin:auto;padding:clamp(22px,5vw,44px) 6vw 64px}
        header,aside{font:500 .824rem/1.5 -apple-system,sans-serif}
        header{display:flex;align-items:center;gap:9px;letter-spacing:.13em;font-size:min(.647rem,5vw);font-weight:600}
        header span{margin-left:auto;color:#686a6c}header svg{width:19px;height:21px}
        figure{margin:20px 0 24px;border-radius:14px;overflow:hidden}
        figure svg{display:block;width:100%;height:auto}
        h1{font:400 min(clamp(1.765rem,4vw,2.118rem),16vw)/1.12 Georgia,serif;letter-spacing:-.04em;margin:0}
        aside{border-top:1px solid #d8d6d0;padding-top:18px;color:#58595a;margin-top:30px}
        @media(prefers-color-scheme:dark){body{background:#181918;color:#fbf9f1}aside,header span{color:#c5c4bf}}
        </style></head><body><main>
        <header><svg viewBox="0 0 36 41" aria-hidden="true"><path fill="currentColor"
        d="M2 16a16 16 0 0 1 32 0h-6a10 10 0 0 0-20 0zM0 17h10v3H0zm2 4h6v16H2zM0 38h10v3H0zM26 17h10v3H26zm2 4h6v16h-6zM26 38h10v3H26z"/></svg>
        EDEN FIELD GUIDE <span>\(number) / 02</span></header>
        <figure aria-hidden="true">\(image)</figure><h1>\(title)</h1>
        <p>\(story)</p><p>\(action)</p><aside>\(tip)</aside></main></body></html>
        """.utf8)
    }
}

public final class GuidePages: NSObject, WKURLSchemeHandler {
    public func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let page = FieldGuide(url: url) else {
            task.didFailWithError(URLError(.resourceUnavailable))
            return
        }
        let data = page.document()
        task.didReceive(URLResponse(url: url, mimeType: "text/html", expectedContentLength: data.count,
                                    textEncodingName: "utf-8"))
        task.didReceive(data)
        task.didFinish()
    }

    public func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
