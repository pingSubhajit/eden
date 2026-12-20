import AppKit
import EdenCore
import XCTest
@testable import Eden

/// The Spotify app's song at the foot of the sidebar (Spotify.swift):
/// which look at Spotify shows the row, its pause and play, and what it
/// keeps when paused or put away. A stand-in source answers instead of
/// Spotify, so nothing is asked of the app or of macOS.
@MainActor
final class SpotifyTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "spotify-\(getpid())", 1)
        super.setUp()
    }

    @MainActor
    private final class FakeSpotify {
        var pid: pid_t? = 42
        var permissionReply: SpotifyPermissionReply = .allowed
        var reply: SpotifyReply = .stopped
        var asked: [Bool] = []
        var queries = 0
        var sent: [SpotifyCommand] = []
        var activated = 0
        /// Run an action between reading the song and returning that answer.
        var duringQuery: (() -> Void)?

        func player(enabled: Bool = true) -> SpotifyPlayer {
            let source = SpotifySource(
                running: { [weak self] in self?.pid },
                permission: { [weak self] _, ask in
                    guard let self else { return .failed }
                    self.asked.append(ask)
                    return self.permissionReply
                },
                query: { [weak self] _ in
                    guard let self else { return .failed }
                    self.queries += 1
                    let answer = self.reply
                    self.duringQuery?()
                    self.duringQuery = nil
                    return answer
                },
                send: { [weak self] _, command in self?.sent.append(command) },
                activate: { [weak self] in self?.activated += 1 },
                polls: false
            )
            let player = SpotifyPlayer(source: source)
            player.setEnabled(enabled)
            return player
        }
    }

    func testPlayingSongShowsTheRow() async {
        let fake = FakeSpotify()
        let player = fake.player()
        let track = SpotifyTrack(title: "One More Time", artist: "Daft Punk")
        fake.reply = .playing(track)
        await player.refresh()

        XCTAssertEqual(player.state, .playing)
        XCTAssertEqual(player.label, "One More Time · Daft Punk")
        XCTAssertTrue(player.showsRow)
        XCTAssertFalse(player.pausedFromHere, "Playing, not paused from our row")
        XCTAssertEqual(fake.asked, [true], "The first look asks permission once")

        await player.refresh()
        XCTAssertEqual(fake.asked, [true], "Allowed since, so no second question")
        XCTAssertEqual(fake.queries, 2)
    }

    func testLabelKeepsJustASongWithNoArtist() {
        XCTAssertEqual(SpotifyTrack(title: "Interlude", artist: "").label, "Interlude")
    }

    func testPauseAndPlayFromTheRow() async {
        let fake = FakeSpotify()
        let player = fake.player()
        fake.reply = .playing(SpotifyTrack(title: "Song", artist: "Artist"))
        await player.refresh()

        player.pauseFromRow()
        XCTAssertEqual(fake.sent, [.pause])
        XCTAssertEqual(player.state, .paused)
        XCTAssertTrue(player.pausedFromHere)
        XCTAssertTrue(player.showsRow, "Paused from the row: it stays with its play")
        XCTAssertEqual(player.label, "Song · Artist", "Still naming the song")

        player.playFromRow()
        XCTAssertEqual(fake.sent, [.pause, .play])
        XCTAssertFalse(player.pausedFromHere)
        XCTAssertEqual(player.state, .playing)
        XCTAssertTrue(player.showsRow)

        // The play didn't take at Spotify: the next look says paused and
        // the row goes, as a tab paused in its page does.
        fake.reply = .paused
        await player.refresh()
        XCTAssertEqual(player.state, .paused)
        XCTAssertFalse(player.showsRow)
    }

    func testAQueryInFlightBeforePauseDoesNotDropThePausedRow() async {
        let fake = FakeSpotify()
        let player = fake.player()
        let song = SpotifyTrack(title: "Song", artist: "Artist")
        fake.reply = .playing(song)
        await player.refresh()

        // A look at Spotify starts, then the pause button is pressed before
        // Spotify answers that look with the old playing state.
        fake.duringQuery = { player.pauseFromRow() }
        await player.refresh()
        fake.reply = .paused

        XCTAssertEqual(player.state, .paused, "The stale look is ignored")
        XCTAssertTrue(player.pausedFromHere)
        XCTAssertTrue(player.showsRow, "Paused from the row, the row and its badge stay")

        await player.refresh()
        XCTAssertEqual(player.state, .paused)
        XCTAssertTrue(player.pausedFromHere)
        XCTAssertTrue(player.showsRow)
    }

    func testPreviousNextAndPausePlaySendTheirCommands() async {
        let fake = FakeSpotify()
        let player = fake.player()
        // Nothing playing out of sight: no transport button sends anything.
        player.previousFromRow()
        player.nextFromRow()
        XCTAssertTrue(fake.sent.isEmpty)

        fake.reply = .playing(SpotifyTrack(title: "Song", artist: "Artist"))
        await player.refresh()
        player.previousFromRow()
        player.nextFromRow()
        player.pauseFromRow()
        // Skipping works while paused from the row too.
        player.nextFromRow()
        player.previousFromRow()
        player.playFromRow()
        XCTAssertEqual(fake.sent, [.previous, .next, .pause, .next, .previous, .play])
    }

    func testEachCommandNamesSpotifysOwnVerb() {
        for (command, verb) in [(SpotifyCommand.previous, "previous track"), (.pause, "pause"),
                                (.play, "play"), (.next, "next track")] {
            let script = SpotifyBridge.script(command)
            XCTAssertTrue(script.contains("tell application id \"com.spotify.client\" to \(verb)"), script)
        }
    }

    func testPausedOutsideHidesAndCloseStaysGoneUntilPlayback() async {
        let fake = FakeSpotify()
        let player = fake.player()
        fake.reply = .playing(SpotifyTrack(title: "First", artist: "Artist"))
        await player.refresh()
        XCTAssertTrue(player.showsRow)

        fake.reply = .paused
        await player.refresh()
        XCTAssertFalse(player.showsRow, "Paused in Spotify itself: nothing to show")

        fake.reply = .playing(SpotifyTrack(title: "First", artist: "Artist"))
        await player.refresh()
        player.pauseFromRow()
        player.close()
        XCTAssertFalse(player.showsRow)
        XCTAssertFalse(player.pausedFromHere)

        fake.reply = .paused
        await player.refresh()
        XCTAssertFalse(player.showsRow, "Closed while paused stays hidden while paused")

        fake.reply = .playing(SpotifyTrack(title: "Second", artist: "Band"))
        await player.refresh()
        XCTAssertTrue(player.showsRow, "Played again: back, naming the new song")
        XCTAssertEqual(player.label, "Second · Band")
    }

    func testCloseWhilePlayingHidesUntilTheNextSong() async {
        let fake = FakeSpotify()
        let player = fake.player()
        let first = SpotifyTrack(title: "First", artist: "Artist")
        fake.reply = .playing(first)
        await player.refresh()
        XCTAssertTrue(player.showsRow)

        player.close()
        XCTAssertFalse(player.showsRow, "Closed: the row goes, the music carries on")
        XCTAssertEqual(player.state, .playing, "Closing doesn't pause Spotify")

        fake.reply = .playing(first)
        await player.refresh()
        XCTAssertFalse(player.showsRow, "Same song playing: still closed")

        let second = SpotifyTrack(title: "Second", artist: "Artist")
        fake.reply = .playing(second)
        await player.refresh()
        XCTAssertTrue(player.showsRow, "Next song: the row is back")
        XCTAssertEqual(player.label, "Second · Artist")
    }

    func testClosingWhilePlayingSurvivesPauseAndResumeOfTheSameSong() async {
        let fake = FakeSpotify()
        let player = fake.player()
        let song = SpotifyTrack(title: "Song", artist: "Artist")
        fake.reply = .playing(song)
        await player.refresh()
        player.close()
        fake.reply = .paused
        await player.refresh()
        XCTAssertFalse(player.showsRow)
        fake.reply = .playing(song)
        await player.refresh()
        XCTAssertFalse(player.showsRow, "The same song stays closed until another starts")
    }

    func testTrackChangeWhilePlayingUpdatesTheLabel() async {
        let fake = FakeSpotify()
        let player = fake.player()
        fake.reply = .playing(SpotifyTrack(title: "First", artist: "Artist"))
        await player.refresh()
        fake.reply = .playing(SpotifyTrack(title: "Second", artist: "Artist"))
        await player.refresh()
        XCTAssertEqual(player.label, "Second · Artist")
    }

    func testDeniedPermissionSendsNoSpotifyEvents() async {
        let fake = FakeSpotify()
        let player = fake.player()
        fake.permissionReply = .denied
        await player.refresh()
        XCTAssertEqual(player.permission, .denied)
        XCTAssertEqual(fake.queries, 0, "Denied: never asks Spotify")
        XCTAssertFalse(player.showsRow)

        // Allowed later in System Settings, without turning the switch off and on.
        fake.permissionReply = .allowed
        fake.reply = .playing(SpotifyTrack(title: "Song", artist: "Artist"))
        await player.refresh()
        XCTAssertEqual(player.permission, .allowed)
        XCTAssertEqual(fake.queries, 1)
        XCTAssertTrue(player.showsRow)
        XCTAssertEqual(fake.asked, [true, false], "The later look checks without asking again")
    }

    func testDeniedBySpotifyHidesTheRow() async {
        let fake = FakeSpotify()
        let player = fake.player()
        fake.reply = .playing(SpotifyTrack(title: "Song", artist: "Artist"))
        await player.refresh()
        XCTAssertTrue(player.showsRow)

        fake.reply = .denied
        await player.refresh()
        XCTAssertEqual(player.permission, .denied)
        XCTAssertFalse(player.showsRow)
    }

    func testSpotifyNotRunningHidesTheRowAndNeverLaunchesIt() async {
        let fake = FakeSpotify()
        let player = fake.player()
        fake.reply = .playing(SpotifyTrack(title: "Song", artist: "Artist"))
        await player.refresh()
        XCTAssertTrue(player.showsRow)

        fake.pid = nil
        await player.refresh()
        XCTAssertEqual(player.state, .notRunning)
        XCTAssertFalse(player.showsRow)
        XCTAssertEqual(fake.queries, 1, "Not open: no script is run that would launch it")

        // No running app means the play/pause buttons have nothing to ask.
        player.pauseFromRow()
        XCTAssertTrue(fake.sent.isEmpty)
    }

    func testClickingTheRowBringsSpotifyForward() async {
        let fake = FakeSpotify()
        let player = fake.player()
        fake.reply = .playing(SpotifyTrack(title: "Song", artist: "Artist"))
        await player.refresh()
        player.activate()
        XCTAssertEqual(fake.activated, 1)
    }

    func testSlowSpotifyKeepsTheLastRow() async {
        let fake = FakeSpotify()
        let player = fake.player()
        fake.reply = .playing(SpotifyTrack(title: "Song", artist: "Artist"))
        await player.refresh()
        fake.reply = .failed
        await player.refresh()
        XCTAssertTrue(player.showsRow, "A slow or busy look doesn't flicker the row away")
        XCTAssertEqual(player.label, "Song · Artist")
    }

    func testArtworkAddressesAreReadFromSpotifyAndKeptOnTheTrack() {
        XCTAssertEqual(SpotifyArtwork.url(from: "spotify:image:abc123")?.absoluteString,
                       "https://i.scdn.co/image/abc123")
        XCTAssertEqual(SpotifyArtwork.url(from: "https://i.scdn.co/image/def456")?.absoluteString,
                       "https://i.scdn.co/image/def456")
        XCTAssertNil(SpotifyArtwork.url(from: nil))
        XCTAssertNil(SpotifyArtwork.url(from: "   "))
        XCTAssertNil(SpotifyArtwork.url(from: "file:///etc/passwd"))
        XCTAssertNil(SpotifyArtwork.url(from: "http://i.scdn.co/image/abc123"))
        XCTAssertNil(SpotifyArtwork.url(from: "spotify:image:"))
        XCTAssertTrue(SpotifyBridge.queryScript.contains("artwork url"))
    }

    func testTrackCarriesItsArtwork() {
        let plain = SpotifyTrack(title: "Song", artist: "Artist")
        let withArt = SpotifyTrack(title: "Song", artist: "Artist", artworkURL: "https://i.scdn.co/image/abc")
        XCTAssertNotEqual(plain, withArt)
        XCTAssertNil(plain.artworkURL)
        XCTAssertEqual(withArt.artworkURL, "https://i.scdn.co/image/abc")
    }

    func testNoPermissionOrCommandsWhileDisabledOrClosed() async {
        let fake = FakeSpotify()
        let player = fake.player(enabled: false)
        fake.reply = .playing(SpotifyTrack(title: "Song", artist: "Artist"))
        await player.refresh()
        fake.pid = nil
        player.setEnabled(true)
        await player.refresh()
        XCTAssertTrue(fake.asked.isEmpty)
        XCTAssertEqual(fake.queries, 0)
        fake.pid = 42
        await player.refresh()
        XCTAssertTrue(player.showsRow)
        fake.pid = 43
        player.pauseFromRow()
        XCTAssertTrue(fake.sent.isEmpty)
        XCTAssertFalse(player.showsRow)
        fake.permissionReply = .denied
        await player.refresh()
        XCTAssertEqual(player.permission, .denied)
        XCTAssertEqual(fake.queries, 1)
    }

    func testAQuitDuringAQueryClearsTheOldSong() async {
        let fake = FakeSpotify()
        let player = fake.player()
        fake.reply = .playing(SpotifyTrack(title: "Song", artist: "Artist"))
        await player.refresh()
        XCTAssertTrue(player.showsRow)
        fake.duringQuery = { [weak fake] in fake?.pid = nil }
        await player.refresh()
        XCTAssertFalse(player.showsRow)
        XCTAssertNil(player.track)
    }

    func testTurningOffDiscardsAnOutstandingQuery() async {
        let fake = FakeSpotify()
        let player = fake.player()
        fake.reply = .playing(SpotifyTrack(title: "Song", artist: "Artist"))
        fake.duringQuery = { player.setEnabled(false) }
        await player.refresh()
        XCTAssertEqual(fake.queries, 1)
        XCTAssertFalse(player.showsRow)
        XCTAssertNil(player.track)
        player.nextFromRow()
        player.activate()
        XCTAssertTrue(fake.sent.isEmpty)
        XCTAssertEqual(fake.activated, 0)
    }

    func testReplyKeepsPunctuationAndFailsClosedOnMissingFields() {
        let reply = ["playing", "One, Two", "", "spotify:image:abc"].joined(separator: "\u{1f}")
        XCTAssertEqual(SpotifyBridge.reply(text: reply, error: nil),
                       .playing(SpotifyTrack(title: "One, Two", artist: "", artworkURL: "spotify:image:abc")))
        XCTAssertEqual(SpotifyBridge.reply(text: "playing\u{1f}one", error: nil), .failed)
        XCTAssertEqual(SpotifyBridge.reply(text: "closed", error: nil), .notRunning)
        XCTAssertEqual(SpotifyBridge.reply(text: "paused", error: nil), .paused)
        XCTAssertEqual(SpotifyBridge.reply(text: "stopped", error: nil), .stopped)
        XCTAssertEqual(SpotifyBridge.reply(text: reply, error: -1743), .denied)
    }

    func testCoverRequestsStayOnSpotifyImageServers() {
        for raw in ["https://example.org/image", "https://i.scdn.co.evil.example/image",
                    "https://user@i.scdn.co/image/123", "https://i.scdn.co:8080/image/123",
                    "spotify:image:../other", "https://127.0.0.1/image"] {
            XCTAssertNil(SpotifyArtwork.url(from: raw), raw)
        }
    }

    func testSettingsAreOptInAndRememberTheRowStyle() throws {
        let key = SpotifyPlayer.settingKey
        let keys = [key, SpotifyRowStyle.key, "sidebar.player"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer {
            SpotifyPlayer.shared.setEnabled(false)
            for (key, value) in saved { Store.settings.set(value, forKey: key) }
        }
        keys.forEach(Store.settings.removeObject(forKey:))
        let prefs = Preferences()
        XCTAssertFalse(prefs.showsSpotifyPlayer)
        XCTAssertEqual(prefs.spotifyRowStyle, .thin)
        XCTAssertNil(Store.settings.object(forKey: key))
        XCTAssertNil(Store.settings.object(forKey: SpotifyRowStyle.key))
        let toggle = try XCTUnwrap(SettingsIndex.item(key))
        let style = try XCTUnwrap(SettingsIndex.item(SpotifyRowStyle.key))
        XCTAssertEqual(toggle.page, .appearance)
        XCTAssertEqual(toggle.group, "tablook")
        XCTAssertEqual(style.parent, toggle.id)
        XCTAssertEqual(style.kind, .wide)
        XCTAssertTrue(SettingsIndex.find("album art").contains { $0.id == style.id })
        XCTAssertTrue(SettingsIndex.find("spotify").contains { $0.id == key })
        XCTAssertFalse(SettingsIndex.applies(style, prefs))
        XCTAssertEqual(SettingsIndex.needs(style), "Turn on Spotify in the sidebar")
        prefs.showsSpotifyPlayer = true
        XCTAssertTrue(SettingsIndex.applies(style, prefs))
        XCTAssertEqual(SpotifyRow.height(prefs: prefs), prefs.sideRow)
        prefs.spotifyRowStyle = .artwork
        XCTAssertGreaterThan(SpotifyRow.height(prefs: prefs), prefs.sideRow)
        let restored = Preferences()
        XCTAssertTrue(restored.spotifyEnabled)
        XCTAssertEqual(restored.spotifyRowStyle, .artwork)
        prefs.showsPlayer = false
        XCTAssertFalse(prefs.spotifyEnabled)
        XCTAssertFalse(SettingsIndex.applies(toggle, prefs))
        XCTAssertFalse(SettingsIndex.applies(style, prefs))
    }
}
