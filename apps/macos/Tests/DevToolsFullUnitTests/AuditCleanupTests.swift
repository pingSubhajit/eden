import AppKit
import WebKit
import XCTest
@testable import DevToolsLite

@MainActor
final class AuditCleanupTests: XCTestCase {
    func testLiteReleasesTheCurrentPageOnCompletionAndRemoval() async throws {
        _ = NSApplication.shared
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        let url = try XCTUnwrap(URL(string: "data:text/html,Audit"))
        web.load(URLRequest(url: url))
        for _ in 0..<200 where web.isLoading || web.url == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(web.url, url)
        let host = TestHost()
        let plugin = LitePlugin()
        host.onRearm = { [weak plugin] page in
            let controller = page.configuration.userContentController
            controller.removeAllUserScripts()
            for script in plugin?.scripts(webView: page) ?? [] { controller.addUserScript(script) }
        }
        plugin.start(host: host)
        plugin.open("lighthouse", webView: web)
        let session = try XCTUnwrap(plugin.session(web))
        let audit = session.lighthouse
        func observing() async -> Bool? {
            try? await web.callAsyncJavaScript("return Boolean(window.__edenDeveloperLoad)", arguments: [:],
                                              in: nil, contentWorld: session.auditWorld) as? Bool
        }
        for removing in [false, true] {
            audit.run()
            var started = false
            for _ in 0..<200 {
                if await observing() == true { started = true; break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertTrue(started)
            if removing {
                plugin.shutdown()
            } else {
                for _ in 0..<300 where audit.running { try await Task.sleep(for: .milliseconds(20)) }
                XCTAssertNotNil(audit.report)
            }
            let stillObserving = await observing()
            XCTAssertFalse(audit.running)
            XCTAssertEqual(stillObserving, false)
            XCTAssertTrue(web.configuration.userContentController.userScripts.isEmpty)
        }
    }
}
