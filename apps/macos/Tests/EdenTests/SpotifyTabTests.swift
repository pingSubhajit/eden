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

    func testWebPlaybackOwnsOneSidebarRowWhenTheDesktopAppMirrorsIt() async throws {
        let music = try await fixture()
        let other = try await fixture(origin: "https://other.example/")
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.showsPlayer, prefs.showsSpotifyPlayer)
        defer {
            browser.closeAll()
            (prefs.showsPlayer, prefs.showsSpotifyPlayer) = saved
        }
        prefs.showsPlayer = true
        prefs.showsSpotifyPlayer = true
        for tab in [music, other] {
            browser.prepare(tab)
            browser.insert(tab, at: browser.tabs.count)
        }
        browser.activeID = other.id
        let app = SpotifyTests.FakeSpotify()
        let desktop = app.player()
        app.reply = .playing(SpotifyTrack(title: "First", artist: "A, B"))
        await desktop.refresh()
        let sidebar = SideBar(browser: browser, prefs: prefs, spotify: desktop)
        XCTAssertTrue(sidebar.showsSeparateDesktopPlayer, "An open but silent tab has no player")
        music.noisy = true
        XCTAssertTrue(browser.player === music)
        XCTAssertFalse(sidebar.showsSeparateDesktopPlayer, "The app mirrors the tab")
        app.duringQuery = {
            music.stilled = true
            music.noisy = false
        }
        await desktop.refresh()
        XCTAssertFalse(sidebar.showsSeparateDesktopPlayer, "Keep the tab's Play button while the app catches up")
        await desktop.refresh()
        XCTAssertFalse(desktop.takesOver(from: music), "A query begun before the pause does not count")
        await desktop.refresh()
        XCTAssertTrue(desktop.takesOver(from: music), "The same song resumed between checks")
        XCTAssertFalse(sidebar.showsSeparateDesktopPlayer)
        desktop.pauseFromRow()
        XCTAssertTrue(desktop.takesOver(from: music), "The app's Play button stays in the slot")
        desktop.playFromRow()
        XCTAssertEqual(app.sent, [.pause, .play])
        app.sent.removeAll()

        app.reply = .paused
        await desktop.refresh()
        XCTAssertFalse(desktop.takesOver(from: music))
        app.reply = .playing(SpotifyTrack(title: "First", artist: "A, B"))
        await desktop.refresh()
        XCTAssertFalse(desktop.takesOver(from: music), "One stale report is not enough")
        await desktop.refresh()
        XCTAssertTrue(desktop.takesOver(from: music), "The same song restarted after a reported pause")
        music.stilled = false
        music.noisy = true
        XCTAssertFalse(desktop.takesOver(from: music))
        music.stilled = true
        music.noisy = false
        app.reply = .playing(SpotifyTrack(title: "Next", artist: "C"))
        await desktop.refresh()
        XCTAssertFalse(desktop.takesOver(from: music))
        await desktop.refresh()
        XCTAssertTrue(desktop.takesOver(from: music), "New desktop playback takes the slot")
        music.stilled = false
        XCTAssertFalse(desktop.takesOver(from: music))
        XCTAssertTrue(sidebar.showsSeparateDesktopPlayer, "The app takes over when the tab lets go")
        browser.activeID = music.id
        other.noisy = true
        XCTAssertTrue(browser.player === other)
        XCTAssertTrue(sidebar.showsSeparateDesktopPlayer, "Unrelated audio keeps both players")
        XCTAssertTrue(app.sent.isEmpty)
    }

    func testCloseDismissesReplacedWebPlayersAcrossWindows() async throws {
        let first = try await fixture()
        let second = try await fixture()
        let other = try await fixture(origin: "https://other.example/")
        let tabs = [first, second, other]
        let windows = tabs.map { _ in Browser(record: WindowRecord()) }
        let prefs = windows[0].prefs
        let saved = (prefs.showsPlayer, prefs.showsSpotifyPlayer)
        defer {
            for browser in windows.reversed() { Browsers.discard(browser) }
            (prefs.showsPlayer, prefs.showsSpotifyPlayer) = saved
        }
        prefs.showsPlayer = true
        prefs.showsSpotifyPlayer = true
        for (browser, tab) in zip(windows, tabs) {
            Browsers.register(browser)
            browser.prepare(tab)
            browser.insert(tab, at: browser.tabs.count)
            browser.activeID = nil
        }
        let newer = try await fixture(origin: "https://newer.example/")
        let window = windows[0]
        window.prepare(newer)
        window.insert(newer, at: window.tabs.count)
        window.activeID = nil
        let app = SpotifyTests.FakeSpotify()
        let desktop = app.player()
        for paused in [false, true] {
            for (browser, tab) in zip(windows, tabs) {
                tab.noisy = true
                tab.stilled = true
                tab.noisy = false
                XCTAssertTrue(browser.player === tab)
            }
            app.reply = .playing(SpotifyTrack(title: paused ? "Second" : "First", artist: "A"))
            await desktop.refresh()
            await desktop.refresh()
            if paused { desktop.pauseFromRow() }
            XCTAssertTrue(desktop.takesOver(from: first))
            XCTAssertTrue(desktop.takesOver(from: second))
            newer.noisy = true
            XCTAssertTrue(window.player === newer)
            desktop.close()
            XCTAssertTrue(window.player === newer)
            newer.noisy = false
            XCTAssertNil(window.player, "Stopping a newer sound must not bring back dismissed controls")
            XCTAssertFalse(first.stilled)
            XCTAssertFalse(second.stilled)
            XCTAssertTrue(other.stilled, "An unrelated player stays paused")
            XCTAssertFalse(desktop.showsRow)
        }
        XCTAssertEqual(app.sent, [.pause], "Closing must not change playback")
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
