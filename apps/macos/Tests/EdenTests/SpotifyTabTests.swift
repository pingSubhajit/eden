import AppKit
import WebKit
import XCTest
@testable import Eden

/// A local document with the web player's controls. No music, sign-in,
/// artwork request or Automation permission needed.
@MainActor
final class SpotifyTabTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "web-music-\(getpid())", 1)
        super.setUp()
    }

    private func fixture(shy: Bool = false, origin: String = "https://open.spotify.com/") async throws -> Tab {
        _ = NSApplication.shared
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(shy: shy, configuration: configuration)
        let url = try XCTUnwrap(URL(string: origin))
        tab.setAddressOptimistically(url)
        tab.web.loadHTMLString("""
            <title>Music fixture</title>
            <a href="/track/unrelated">A song in a playlist</a>
            <div data-testid="now-playing-widget">
              <a href="/track/one">First</a>
              <a href="/artist/a">A</a><a href="/artist/b">B</a>
            </div>
            <button data-testid="control-button-skip-back" aria-disabled="true" onclick="hits+='B'"></button>
            <button data-testid="control-button-playpause" onclick="hits+='P'"></button>
            <button data-testid="control-button-skip-forward" onclick="hits+='F'"></button>
            <script>window.hits='';</script>
            """, baseURL: url)
        let deadline = Date().addingTimeInterval(10)
        while tab.web.title != "Music fixture" || tab.web.isLoading {
            guard Date() < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(20))
        }
        return tab
    }

    func testSongChangesWithoutNavigationAndOnlyTrustedCoversAreUsed() async throws {
        let tab = try await fixture()
        defer { tab.close() }
        let first = await SpotifyTab.read(tab)
        XCTAssertEqual(first?.track, SpotifyTrack(title: "First", artist: "A, B"))
        XCTAssertEqual(first?.hasToggle, true)
        XCTAssertEqual(first?.previous, false)
        XCTAssertEqual(first?.next, true)
        _ = try await tab.web.evaluateJavaScript("""
            document.querySelector('[data-testid="control-button-playpause"]').remove();
            navigator.mediaSession.metadata = new MediaMetadata({
              title: "Second", artist: "C", artwork: [
                {src: "https://other.example/cover"}, {src: "https://i.scdn.co/image/cover"}
              ]
            });
            void 0
            """)
        let second = await SpotifyTab.read(tab)
        XCTAssertEqual(second?.hasToggle, false, "The ordinary pause stays available with metadata alone")
        XCTAssertEqual(second?.track, SpotifyTrack(title: "Second", artist: "C", artworkURL: "https://i.scdn.co/image/cover"))
        _ = try await tab.web.evaluateJavaScript("""
            navigator.mediaSession.metadata = null;
            document.querySelector('[data-testid="now-playing-widget"]').remove()
            """)
        let empty = await SpotifyTab.read(tab)
        XCTAssertNil(empty, "No title from an unrelated playlist")
    }

    func testControlsGoOnlyToThePlayingTabAndCanResumeFromTheHoverCard() async throws {
        let tab = try await fixture()
        defer { tab.close() }
        tab.noisy = true
        SpotifyTab.send(.previous, to: tab)
        SpotifyTab.send(.next, to: tab)
        SpotifyTab.send(.pause, to: tab)
        XCTAssertTrue(tab.stilled)
        tab.noisy = false
        tab.playAgain()
        tab.playAgain() // A double-click while WebKit still reports silence.
        _ = try await tab.web.evaluateJavaScript("navigator.mediaSession.playbackState = 'playing'")
        try await Task.sleep(for: .milliseconds(1100))
        tab.playAgain() // Still buffering. The button must not toggle back.
        let clicks = try await tab.web.evaluateJavaScript("window.hits") as? String
        XCTAssertEqual(clicks, "FPP")
        // Playback failed and the site went back to paused. Retry from the same row.
        _ = try await tab.web.evaluateJavaScript("navigator.mediaSession.playbackState = 'paused'")
        tab.playAgain()
        let retried = try await tab.web.evaluateJavaScript("window.hits") as? String
        XCTAssertEqual(retried, "FPPP")
        tab.leaving()
        XCTAssertFalse(tab.stilled)
        XCTAssertFalse(tab.pausedWithSpotify)
    }

    func testMissingControlDoesNotLatchResume() async throws {
        let tab = try await fixture()
        defer { tab.close() }
        tab.noisy = true
        SpotifyTab.send(.pause, to: tab)
        tab.noisy = false
        _ = try await tab.web.evaluateJavaScript("document.querySelector('[data-testid=control-button-playpause]').disabled = true")
        tab.playAgain()
        let paused = try await tab.web.evaluateJavaScript("window.hits") as? String
        XCTAssertEqual(paused, "P")
        XCTAssertTrue(tab.stilled)
        _ = try await tab.web.evaluateJavaScript("document.querySelector('[data-testid=control-button-playpause]').disabled = false")
        tab.playAgain()
        let clicks = try await tab.web.evaluateJavaScript("window.hits") as? String
        XCTAssertEqual(clicks, "PP")
    }

    func testPrivateTabsOtherOriginsAndPendingNavigationStayPlain() async throws {
        for (shy, origin) in [(true, "https://open.spotify.com/"), (false, "https://open.spotify.com.example/"),
                              (false, "http://open.spotify.com/"), (false, "https://open.spotify.com:9443/")] {
            let tab = try await fixture(shy: shy, origin: origin)
            defer { tab.close() }
            tab.setAddressOptimistically(try XCTUnwrap(URL(string: "https://open.spotify.com/")))
            let song = await SpotifyTab.read(tab)
            XCTAssertNil(song)
            SpotifyTab.send(.next, to: tab)
            let clicks = try await tab.web.evaluateJavaScript("window.hits") as? String
            XCTAssertEqual(clicks, "")
        }
        let tab = try await fixture()
        defer { tab.close() }
        tab.setAddressOptimistically(try XCTUnwrap(URL(string: "https://other.example/")))
        XCTAssertFalse(SpotifyTab.accepts(tab))
    }
}
