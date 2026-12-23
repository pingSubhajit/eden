import EdenCore
import SwiftUI
import Testing
import WebKit
@testable import Eden

// SwiftUI has a Tab of its own.
private typealias Tab = Eden.Tab

/// What a page makes of the viewport units, measured in a real web view as
/// PageView shows it.
@MainActor
struct ViewportTests {
    private let address = URL(string: "https://a.example/")!
    private let size = CGSize(width: 390, height: 760)
    private let clock: CGFloat = 60

    private struct Units {
        let small: CGFloat
        let dynamic: CGFloat
        let large: CGFloat
        let plain: CGFloat
    }

    private func units(on tab: Tab) async -> Units? {
        let measured = await tab.ask("""
            ['svh', 'dvh', 'lvh', 'vh'].map(unit => {
              const box = document.querySelector('div');
              box.style.height = '100' + unit;
              return box.getBoundingClientRect().height;
            })
            """) as? [Double]
        guard let measured, measured.count == 4 else { return nil }
        return Units(small: measured[0], dynamic: measured[1], large: measured[2], plain: measured[3])
    }

    private func shown(_ tab: Tab, top: CGFloat, covered: CGFloat) -> some View {
        PageView(tab: tab)
            .environment(\.pageTop, top)
            .environment(\.pageCovered, covered)
            .ignoresSafeArea()
    }

    @Test func unitsFollowWhatTheBarCovers() async throws {
        let stage = try #require(CardPictures.shared.stageInWindow())
        let window = try #require(stage.window)
        let bar = Metrics.foot(safe: window.safeAreaInsets.bottom)
        let tab = Tab(owner: .private)
        tab.restore(url: address, title: "A")

        // Shown before it has a size, as SwiftUI does.
        let host = UIHostingController(rootView: shown(tab, top: clock, covered: bar))
        host.view.frame = .zero
        stage.addSubview(host.view)
        defer { host.view.removeFromSuperview() }
        host.view.layoutIfNeeded()

        func lay(_ other: Tab? = nil, top: CGFloat, covered: CGFloat, height: CGFloat? = nil) {
            host.rootView = shown(other ?? tab, top: top, covered: covered)
            host.view.frame = CGRect(x: 0, y: 0, width: size.width, height: height ?? size.height)
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
        }

        func expect(small: CGFloat, dynamic: CGFloat, large: CGFloat, _ when: Comment) async throws {
            func matches(_ units: Units?) -> Bool {
                units?.small == small && units?.dynamic == dynamic && units?.large == large
            }
            var last = await units(on: tab)
            for _ in 0..<200 where !matches(last) {
                try await Task.sleep(for: .milliseconds(10))
                last = await units(on: tab)
            }
            #expect(matches(last), "\(when): \(String(describing: last))")
        }

        lay(top: clock, covered: bar)
        tab.webView.loadHTMLString("""
            <!doctype html><meta name="viewport" content="width=device-width"><title>Units</title>
            <style>body { margin: 0 }</style><div></div>
            """, baseURL: address)
        for _ in 0..<300 where tab.webView.isLoading || tab.webView.title != "Units" {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(tab.webView.title == "Units")

        let below = size.height - clock
        try await expect(small: below - bar, dynamic: below - bar, large: below, "Below the clock")

        // A page's own field: the keyboard is no part of the small viewport.
        lay(top: clock, covered: bar + 300)
        try await expect(small: below - bar, dynamic: below - bar - 300, large: below, "Keyboard up")

        // Beside the iPad's sidebar nothing lies over the page's foot.
        lay(top: clock, covered: 0)
        try await expect(small: below, dynamic: below, large: below, "Beside the sidebar")

        lay(top: 0, covered: bar)
        try await expect(small: size.height - bar, dynamic: size.height - bar, large: size.height, "Under the clock")
        // The homepage's opening is as tall as this, to the screen's foot.
        #expect(await units(on: tab)?.plain == size.height)

        // Another size with the same bar, then another tab in its place.
        lay(top: 0, covered: bar, height: 500)
        try await expect(small: 500 - bar, dynamic: 500 - bar, large: 500, "A shorter window")
        let next = Tab(owner: .private)
        next.restore(url: address, title: "B")
        lay(next, top: 0, covered: bar, height: 500)
        try #require(next.webView.superview != nil && tab.webView.superview == nil)
        #expect(next.webView.maximumViewportInset == tab.webView.maximumViewportInset)
    }

    /// WebKit may raise an exception for insets with no room between them.
    @Test func aPageTooSmallForTheBarIsToldOnceItHasTheRoom() throws {
        let stage = try #require(CardPictures.shared.stageInWindow())
        let window = try #require(stage.window)
        let bar = Metrics.foot(safe: window.safeAreaInsets.bottom)
        let host = PageHost()
        let page = WKWebView()
        host.show(page)
        stage.addSubview(host)
        defer { host.removeFromSuperview() }

        for (top, height) in [(clock, 0), (clock + 1, 40), (clock, clock + bar)] {
            host.frame = CGRect(x: 0, y: 0, width: size.width, height: height)
            host.edges(top: top, bottom: bar)
            host.layoutIfNeeded()
            try #require(page.frame.height == height)
            #expect(page.maximumViewportInset == .zero)
        }
        // The room alone, with what lies over it as it was.
        host.frame.size.height = size.height
        host.layoutIfNeeded()
        #expect(page.minimumViewportInset == UIEdgeInsets(top: clock, left: 0, bottom: 0, right: 0))
        #expect(page.maximumViewportInset == UIEdgeInsets(top: clock, left: 0, bottom: bar, right: 0))
        // Told already, and then made small.
        host.frame.size.height = 40
        host.layoutIfNeeded()
        #expect(page.frame.height == 40)
    }
}
