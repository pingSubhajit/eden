import AppKit
import Carbon
import EdenCore
import Observation
import SwiftUI

// Spotify's desktop player sits below the tab player. It never needs a
// login. The only web request is for the cover in the Album art style.
//
// Ask macOS for Automation access only once the setting is on and Spotify
// is running. The answer lives in System Settings › Privacy & Security ›
// Automation. Spotify can take time to answer, so ask on a serial queue
// and keep the previous row if a poll times out.

struct SpotifyTrack: Equatable {
    let title: String
    let artist: String
    /// The track's album cover, from the app or web player (usually
    /// https, sometimes a spotify:image: URI). Nil or unloadable: the row
    /// keeps its music-note placeholder.
    let artworkURL: String?

    init(title: String, artist: String, artworkURL: String? = nil) {
        self.title = title
        self.artist = artist
        self.artworkURL = artworkURL
    }

    /// The thin row puts both names on one line.
    var label: String {
        artist.isEmpty ? title : "\(title) · \(artist)"
    }
}

enum SpotifyCommand: String {
    case previous = "previous track"
    case pause
    case play
    case next = "next track"
}

/// What one look at Spotify found.
enum SpotifyReply: Equatable {
    case notRunning
    case stopped
    case playing(SpotifyTrack)
    case paused
    case denied
    case failed
}

/// What macOS said about letting Eden send Spotify Apple events.
enum SpotifyPermissionReply: Equatable {
    case allowed
    case denied
    case notRunning
    case undetermined
    case failed
}

/// Everything the player asks of the Mac. The live one talks to Spotify's
/// own scripting dictionary; tests hand in their own answers so they never
/// open Spotify, prompt for Automation or wait on a timer.
@MainActor
struct SpotifySource {
    /// The running Spotify app's process, nil when it isn't open. Checked
    /// before any Apple event, since asking a script by bundle id would
    /// launch the app.
    let running: () -> pid_t?
    /// Whether Eden may control Spotify; ask brings up macOS's question
    /// when it hasn't been answered yet.
    let permission: (pid_t, Bool) async -> SpotifyPermissionReply
    let query: (pid_t) async -> SpotifyReply
    /// Sent without waiting: the next look picks up whether it worked.
    let send: (pid_t, SpotifyCommand) -> Void
    let activate: () -> Void
    /// False for the shared player in a test run: it never starts a timer.
    let polls: Bool

    static let live = SpotifySource(
        running: { SpotifyBridge.running?.processIdentifier },
        permission: { pid, ask in await SpotifyBridge.shared.permission(pid: pid, ask: ask) },
        query: { pid in await SpotifyBridge.shared.query(pid: pid) },
        send: { pid, command in SpotifyBridge.shared.send(command, pid: pid) },
        activate: { SpotifyBridge.running?.activate(options: []) },
        polls: true
    )

    static let quiet = SpotifySource(
        running: { nil },
        permission: { _, _ in .notRunning },
        query: { _ in .notRunning },
        send: { _, _ in },
        activate: {},
        polls: false
    )
}

/// The Apple events themselves, on one background queue so a slow or
/// unanswered Spotify never holds the window and only one ask is in flight.
final class SpotifyBridge: Sendable {
    static let bundleID = "com.spotify.client"
    static let shared = SpotifyBridge()

    private let queue = DispatchQueue(label: "com.subhajit.eden.beta.spotify", qos: .utility)

    @MainActor
    static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first { !$0.isTerminated }
    }

    func permission(pid: pid_t, ask: Bool) async -> SpotifyPermissionReply {
        await withCheckedContinuation { continuation in
            queue.async {
                // The address has to name a running app, which SpotifyBridge.running
                // checked on the main thread before this was asked.
                let target = NSAppleEventDescriptor(processIdentifier: pid)
                guard let address = target.aeDesc else {
                    continuation.resume(returning: .failed)
                    return
                }
                let status = AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, ask)
                let reply: SpotifyPermissionReply
                switch status {
                case noErr: reply = .allowed
                case OSStatus(errAEEventNotPermitted): reply = .denied
                case OSStatus(errAEEventWouldRequireUserConsent): reply = .undetermined
                case OSStatus(procNotFound): reply = .notRunning
                default: reply = .failed
                }
                continuation.resume(returning: reply)
            }
        }
    }

    func query(pid: pid_t) async -> SpotifyReply {
        await withCheckedContinuation { continuation in
            queue.async {
                let (text, error) = Self.run(Self.queryScript, pid: pid)
                continuation.resume(returning: Self.reply(text: text, error: error))
            }
        }
    }

    static func reply(text: String?, error: Int?) -> SpotifyReply {
        if let error { return reply(for: error) }
        // Character 31 separates fields, leaving commas in song names alone.
        let parts = (text ?? "").components(separatedBy: "\u{1f}")
        switch parts.first {
        case "playing":
            guard parts.count == 4, !parts[1].isEmpty else { return .failed }
            return .playing(SpotifyTrack(title: parts[1], artist: parts[2],
                                         artworkURL: parts[3].isEmpty ? nil : parts[3]))
        case "paused": return .paused
        case "stopped": return .stopped
        case "closed": return .notRunning
        default: return .failed
        }
    }

    func send(_ command: SpotifyCommand, pid: pid_t) {
        queue.async {
            _ = Self.run(Self.script(command), pid: pid)
        }
    }

    private static func reply(for error: Int) -> SpotifyReply {
        switch error {
        case errAEEventNotPermitted: return .denied
        case procNotFound: return .notRunning
        default: return .failed
        }
    }

    /// Returns the script's text, or its AppleScript error number.
    private static func run(_ source: String, pid: pid_t) -> (String?, Int?) {
        // Spotify may have quit or restarted while the request was queued.
        guard let app = NSRunningApplication(processIdentifier: pid),
              app.bundleIdentifier == bundleID, !app.isTerminated else { return (nil, procNotFound) }
        guard let script = NSAppleScript(source: source) else { return (nil, nil) }
        var info: NSDictionary?
        let result = script.executeAndReturnError(&info)
        if let info {
            return (nil, (info[NSAppleScript.errorNumber] as? NSNumber)?.intValue)
        }
        return (result.stringValue, nil)
    }

    static let queryScript = """
    if application id "com.spotify.client" is not running then return "closed"
    with timeout of 5 seconds
      tell application id "com.spotify.client"
        if player state is playing then
          set t to current track
          set art to ""
          try
            set art to (artwork url of t) as text
          end try
          return "playing" & (character id 31) & (name of t) & (character id 31) & (artist of t) & (character id 31) & art
        else if player state is paused then
          return "paused"
        else
          return "stopped"
        end if
      end tell
    end timeout
    """

    static func script(_ command: SpotifyCommand) -> String {
        """
        if application id "com.spotify.client" is not running then return "closed"
        with timeout of 2 seconds
          tell application id "com.spotify.client" to \(command.rawValue)
        end timeout
        """
    }
}

/// All windows share a single poll and transport, as they share the app.
@MainActor
final class SpotifyPlayer: ObservableObject {
    static let shared = SpotifyPlayer(source: Store.testing ? .quiet : .live)
    nonisolated static let settingKey = "sidebar.spotify"
    /// How often the open app is asked what it plays.
    static let interval: Swift.Duration = .milliseconds(1500)

    enum State: Equatable {
        case notRunning
        case stopped
        case playing
        case paused
    }

    enum Permission: Equatable {
        case unknown
        case allowed
        case denied
    }

    @Published private(set) var state: State = .notRunning
    @Published private(set) var track: SpotifyTrack?
    @Published private(set) var permission: Permission = .unknown
    /// Paused from the row, so it stays with its play, as a tab's row does,
    /// until it plays again or is closed.
    @Published private(set) var pausedByUs = false

    // Only a paused web row needs to watch repeated reports of the same
    // song. Publishing every check on the player would redraw every sidebar.
    @Observable fileprivate final class PlaybackChecks {
        var last: ContinuousClock.Instant?
        var confirmed: ContinuousClock.Instant?
    }
    private let checks = PlaybackChecks()

    /// Closed while this song plays: hidden until another song starts.
    @Published private var hiddenTrack: SpotifyTrack?

    private let source: SpotifySource
    private var task: Task<Void, Never>?
    private var nudge: Task<Void, Never>?
    private var enabled = false
    private var process: pid_t?
    /// Bumped by a command or reset, so a look that started before either
    /// can't put back the state it was asked to leave.
    private var look = 0

    init(source: SpotifySource) {
        self.source = source
    }

    /// The row's title: song and artist, as last heard.
    var label: String { track?.label ?? "Spotify" }

    /// Whether the row itself has something to show: playing, or paused
    /// from the row and not closed, and this song not closed.
    var showsRow: Bool {
        guard let track, track != hiddenTrack else { return false }
        switch state {
        case .playing: return true
        case .paused: return pausedByUs
        case .notRunning, .stopped: return false
        }
    }

    /// The first check after a web pause can still mirror the tab. Two
    /// playing replies also catch a restart of the same song between polls.
    func takesOver(from tab: Tab) -> Bool {
        guard let paused = tab.stilledAt, showsRow, let confirmed = checks.confirmed else { return false }
        return confirmed > paused
    }

    /// Whether it was paused from this row, so the button is a play.
    var pausedFromHere: Bool { state == .paused && pausedByUs }

    /// The setting turned on or off. Off, the timer stops and the row goes;
    /// on, it starts at once, asking macOS for permission if not asked yet.
    func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        enabled = on
        if on {
            if source.polls { start() }
        } else {
            task?.cancel()
            task = nil
            nudge?.cancel()
            nudge = nil
            apply(.notRunning)
        }
    }

    private func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { break }
                await self?.refresh()
                if Task.isCancelled { break }
                do { try await Task.sleep(for: Self.interval) } catch { break }
            }
        }
    }

    /// One look at Spotify: whether the app is open, whether macOS lets
    /// Eden control it, and what it plays. Called by the timer, and by
    /// the tests directly.
    func refresh() async {
        guard enabled, !Task.isCancelled else { return }
        guard let pid = source.running() else { return apply(.notRunning) }
        if process != pid {
            apply(.notRunning)
            process = pid
        }
        look &+= 1
        let token = look
        if permission != .allowed {
            // After a refusal, check for changes in System Settings silently.
            let status = await source.permission(pid, permission == .unknown)
            guard !Task.isCancelled, token == look else { return }
            switch status {
            case .allowed: setPermission(.allowed)
            case .denied: return apply(.denied)
            case .notRunning: return apply(.notRunning)
            case .undetermined:
                setPermission(.unknown)
                return
            case .failed: return
            }
            guard source.running() == pid else { return apply(.notRunning) }
        }
        let asked = ContinuousClock.now
        let reply = await source.query(pid)
        guard !Task.isCancelled, token == look else { return }
        guard source.running() == pid else { return apply(.notRunning) }
        apply(reply, asked: asked)
    }

    private func apply(_ reply: SpotifyReply, asked: ContinuousClock.Instant = .now) {
        switch reply {
        case .notRunning:
            process = nil
            if permission == .allowed { setPermission(.unknown) }
            reset()
        case .stopped:
            reset(state: .stopped)
        case .denied:
            setPermission(.denied)
            reset()
        case .failed:
            // A slow or busy Spotify keeps what the row last showed.
            break
        case .paused:
            if state != .paused { state = .paused }
        case .playing(let now):
            checks.confirmed = state == .playing || pausedByUs ? checks.last : nil
            checks.last = asked
            if let hidden = hiddenTrack, hidden != now { hiddenTrack = nil }
            if pausedByUs { pausedByUs = false }
            if track != now { track = now }
            if state != .playing { state = .playing }
        }
    }

    private func reset(state newState: State = .notRunning) {
        look &+= 1
        checks.last = nil
        checks.confirmed = nil
        if state != newState { state = newState }
        if track != nil { track = nil }
        if pausedByUs { pausedByUs = false }
        if hiddenTrack != nil { hiddenTrack = nil }
    }

    private func setPermission(_ value: Permission) {
        if permission != value { permission = value }
    }

    /// Sends a command and, when polling, looks again sooner than the next
    /// interval: a skip changes the song's name, and play or pause should
    /// be confirmed as it took at Spotify rather than waiting out the beat.
    private func send(_ command: SpotifyCommand) {
        guard enabled, permission == .allowed, let process, source.running() == process else {
            return apply(.notRunning)
        }
        look &+= 1
        source.send(process, command)
        guard source.polls else { return }
        nudge?.cancel()
        nudge = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    /// The row's pause: Spotify paused, the row kept with its play.
    func pauseFromRow() {
        guard state == .playing, track != nil else { return }
        pausedByUs = true
        state = .paused
        send(.pause)
    }

    /// The row's play: Spotify asked to play again, the row playing until
    /// the next look says otherwise.
    func playFromRow() {
        guard pausedFromHere else { return }
        pausedByUs = false
        if track != nil { state = .playing }
        send(.play)
    }

    /// The row's previous track. Works while paused from the row too, as
    /// Spotify's own player buttons do; the next look tells what it plays.
    func previousFromRow() {
        guard state == .playing || pausedFromHere else { return }
        send(.previous)
    }

    /// The row's next track, as above.
    func nextFromRow() {
        guard state == .playing || pausedFromHere else { return }
        send(.next)
    }

    /// The row's close: while this song plays, hidden until another song
    /// starts; while paused from the row, hidden until Spotify plays again.
    /// Closing never pauses or stops the music itself.
    func close() {
        guard showsRow else { return }
        // The app row goes from every window together. Dismiss the paused
        // web controls it replaced even if a newer sound has covered them.
        for browser in Browsers.all where browser.prefs.spotifyEnabled {
            for tab in browser.tabs + browser.parkedTabs where takesOver(from: tab) && SpotifyTab.accepts(tab) {
                tab.stilled = false
            }
        }
        if state == .playing, let track {
            hiddenTrack = track
        } else {
            pausedByUs = false
        }
    }

    /// A click on the row brings the Spotify app to the front.
    func activate() {
        guard enabled, showsRow else { return }
        source.activate()
    }
}

/// The desktop player can sit alongside audio from another site.
struct SpotifyRow: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var player: SpotifyPlayer

    private static let icon: NSImage? = {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: SpotifyBridge.bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }()

    /// The row's height, which the column's foot leaves room for.
    static func height(prefs: Preferences) -> CGFloat {
        switch prefs.spotifyRowStyle {
        case .thin: return prefs.sideRow
        case .artwork: return prefs.roomyTabs ? 50 : 44
        }
    }

    var body: some View {
        if let track = player.track {
            SpotifyCard(prefs: prefs, track: track, icon: Self.icon, paused: player.pausedFromHere,
                        destination: "Go to Spotify", activate: player.activate, close: player.close) { command in
                switch command {
                case .previous: player.previousFromRow()
                case .next: player.nextFromRow()
                case .play: player.playFromRow()
                case .pause: player.pauseFromRow()
                }
            }
        }
    }
}

/// The two players share a look, but each controls only its own source.
struct SpotifyCard: View {
    @Environment(\.greys) private var greys
    @ObservedObject var prefs: Preferences
    let track: SpotifyTrack
    let icon: NSImage?
    let paused: Bool
    var canGoBack = true
    var canGoForward = true
    let destination: String
    let activate: () -> Void
    let close: () -> Void
    let send: (SpotifyCommand) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var reduced: Bool { reduceMotion || prefs.instantMotion }

    @State private var hovering = false
    @State private var hoveringClose = false
    /// Each line of the taller row slides only under its own pointer, not
    /// whenever the whole card is hovered.
    @State private var hoveringTitle = false
    @State private var hoveringArtist = false
    /// The thin row's one line slides under its pointer too.
    @State private var hoveringLabel = false

    /// The cover's side: 4 points inside the row above and below.
    private var coverSide: CGFloat { prefs.roomyTabs ? 42 : 36 }
    /// The taller card keeps the cover's 4-point inset on every side; the
    /// thin row follows the tab rows' leading room.
    private var leadingInset: CGFloat { prefs.spotifyRowStyle == .artwork ? 4 : Metrics.rowInset }
    private var trailingInset: CGFloat { prefs.spotifyRowStyle == .artwork ? 4 : Metrics.rowCrossInset }
    private var titleColour: Color { hovering ? Palette.ink.opacity(0.7) : Palette.muted }
    private var artistColour: Color { hovering ? Palette.ink.opacity(0.55) : Palette.muted.opacity(0.8) }

    var body: some View {
        // In a narrow column the words are what give way first: the taller
        // look falls back to the thin one, and then to the icon and controls
        // alone, so the buttons never spill past the column's edge.
        ViewThatFits(in: .horizontal) {
            if prefs.spotifyRowStyle == .artwork { artworkLine }
            thinLine
            compactLine
        }
        .padding(.leading, leadingInset)
        .padding(.trailing, trailingInset)
        .frame(height: SpotifyRow.height(prefs: prefs))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
                .fill(hovering ? greys.hover : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous))
        .onTapGesture { activate() }
        .onHover { hovering = $0 }
        .help(destination)
        // The badge crosses the rounded corner. Give it its own hit area
        // outside the card's tap gesture so the whole circle takes clicks.
        .overlay(alignment: .topTrailing) {
            closeBadge
                .offset(x: 7, y: -7)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(track.label)
        .accessibilityAction(named: Text(destination)) { activate() }
        .accessibilityAction(named: "Close") { close() }
        .animation(Motion.quick, value: hovering)
        .animation(Motion.quick, value: paused)
    }

    private var artworkLine: some View {
        HStack(spacing: Metrics.rowSpacing) {
            SpotifyArtworkView(urlString: track.artworkURL, side: coverSide)
            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(text: track.title, size: prefs.sideTitle,
                            weight: .medium, colour: titleColour, hovering: hoveringTitle, reduced: reduced)
                    .onHover { hoveringTitle = $0 }
                MarqueeText(text: track.artist,
                            size: max(10.5, prefs.sideTitle - 1.5),
                            colour: artistColour, hovering: hoveringArtist, reduced: reduced)
                    .onHover { hoveringArtist = $0 }
            }
            .frame(minWidth: 48, maxWidth: .infinity, alignment: .leading)
            transport
        }
    }

    private var thinLine: some View {
        HStack(spacing: Metrics.rowSpacing) {
            Mark(icon: icon, letter: "S", size: prefs.sideMark)
            MarqueeText(text: track.label, size: prefs.sideTitle,
                        colour: titleColour, hovering: hoveringLabel, reduced: reduced)
                .onHover { hoveringLabel = $0 }
                .frame(minWidth: 48, maxWidth: .infinity)
            transport
        }
    }

    private var compactLine: some View {
        HStack(spacing: 0) {
            Mark(icon: icon, letter: "S", size: prefs.sideMark)
            Spacer(minLength: 4)
            transport
        }
    }

    @ViewBuilder
    private var closeBadge: some View {
        // Paused from the row, the close badge stays in sight with the play
        // button: closing is then the way to dismiss the paused card, not
        // moving the pointer away. Playing, it follows the pointer as before.
        if hovering || hoveringClose || paused {
            SpotifyCloseBadge(hovering: $hoveringClose, action: close)
                .transition(Motion.reduced ? .identity : .scale(scale: 0.9).combined(with: .opacity))
        }
    }

    private var transport: some View {
        HStack(spacing: 1) {
            SpotifyControlButton(symbol: "backward.fill", help: "Previous") { send(.previous) }
                .disabled(!canGoBack).opacity(canGoBack ? 1 : 0.4)
            SpotifyControlButton(symbol: paused ? "play.fill" : "pause.fill",
                                 help: paused ? "Play" : "Pause") {
                send(paused ? .play : .pause)
            }
            SpotifyControlButton(symbol: "forward.fill", help: "Next") { send(.next) }
                .disabled(!canGoForward).opacity(canGoForward ? 1 : 0.4)
        }
    }
}

/// A transport button on the Spotify row: a 20-point target for a 9-point
/// glyph, with a quiet disc under the pointer and a small press response.
private struct SpotifyControlButton: View {
    let symbol: String
    let help: String
    let act: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(hovering ? Palette.ink.opacity(0.82) : Palette.muted)
                .frame(width: 20, height: 20)
                .background(Palette.ink.opacity(hovering ? 0.075 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(SpotifyPressStyle())
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
        .animation(Motion.quick, value: hovering)
    }
}

/// The close button, a small badge on the card's top-right corner under the
/// pointer. Its ground, hairline and shadow keep it legible over the column
/// and over light or dark album art alike.
private struct SpotifyCloseBadge: View {
    @Binding var hovering: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 7.5, weight: .bold))
                .foregroundStyle(hovering ? Palette.ink : Palette.muted)
                .frame(width: 14, height: 14)
                .background(hovering ? Palette.wash : Palette.ground, in: Circle())
                .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
                .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                .scaleEffect(hovering && !Motion.reduced ? 1.05 : 1)
                .frame(width: 18, height: 18)
                .contentShape(Circle())
        }
        .buttonStyle(SpotifyPressStyle())
        .onHover { hovering = $0 }
        .help("Close")
        .accessibilityLabel("Close")
        .animation(Motion.quick, value: hovering)
    }
}

/// A press is felt, not waited on: a small inset and dim, answered at once.
private struct SpotifyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !Motion.reduced ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(Motion.reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.12), value: configuration.isPressed)
    }
}

/// The track's album cover for the taller row, with a muted music note until
/// it arrives or when Spotify gives no usable address. Kept in memory by
/// address, so the every-interval look at Spotify never fetches it again.
private struct SpotifyArtworkView: View {
    let urlString: String?
    let side: CGFloat
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Palette.ink.opacity(0.07))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: side * 0.36, weight: .medium))
                    .foregroundStyle(Palette.muted.opacity(0.7))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .task(id: urlString) {
            image = nil
            let loaded = await SpotifyArtwork.shared.image(for: urlString)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}

/// Album covers from the web player or the app. One fetch per address at
/// a time, cached in memory. Missing covers leave the placeholder.
@MainActor
final class SpotifyArtwork {
    static let shared = SpotifyArtwork()

    private let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 40
        return cache
    }()
    private var tasks: [String: Task<NSImage?, Never>] = [:]

    nonisolated static func url(from string: String?) -> URL? {
        guard var raw = string?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw.hasPrefix("spotify:image:") {
            let id = raw.dropFirst("spotify:image:".count)
            guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
            raw = "https://i.scdn.co/image/\(id)"
        }
        guard let url = URL(string: raw), url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil, url.port == nil,
              let host = url.host?.lowercased(),
              host == "i.scdn.co" || host.hasSuffix(".spotifycdn.com") else { return nil }
        return url
    }

    func image(for string: String?) async -> NSImage? {
        guard let url = Self.url(from: string) else { return nil }
        let key = url.absoluteString
        if let hit = cache.object(forKey: key as NSString) { return hit }
        if let running = tasks[key] { return await running.value }
        let session = ProxyNetwork.kept("spotify-artwork") {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 8
            ProxyNetwork.stamp(config)
            config.httpShouldSetCookies = false
            return URLSession(configuration: config, delegate: CoverRedirects(), delegateQueue: nil)
        }
        let task = Task<NSImage?, Never> {
            guard let (data, response) = try? await Favicons.readIcon(url, session: session, limit: 4_000_000),
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  !data.isEmpty else { return nil }
            return await Favicons.square(data)
        }
        tasks[key] = task
        let loaded = await task.value
        tasks[key] = nil
        if let loaded { cache.setObject(loaded, forKey: key as NSString) }
        return loaded
    }
}

/// Keep redirects on the same image servers we accept from Spotify.
private final class CoverRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(SpotifyArtwork.url(from: request.url?.absoluteString) == nil ? nil : request)
    }
}

/// One line of text that slides sideways under the pointer while it is
/// longer than the room it has, so a whole song and artist can be read in
/// the column. Still by Reduce animations: the cut-off line stays then.
private struct MarqueeText: View {
    let text: String
    let size: CGFloat
    var weight: Font.Weight = .regular
    let colour: Color
    let hovering: Bool
    let reduced: Bool

    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var offset: CGFloat = 0
    /// Kept on the moving drawing while the line glides back after the
    /// pointer leaves, so it never snaps to the resting ellipsis first.
    @State private var showsSliding = false
    @State private var backTask: Task<Void, Never>?

    private var overflow: CGFloat { max(0, textWidth - boxWidth) }
    private var slides: Bool { hovering && overflow > 0.5 && !reduced }

    var body: some View {
        // A clear, flexible placeholder gives the row its room; the text
        // sits over it, so a long song never pushes the icon or buttons out
        // of the column.
        Color.clear
            .frame(height: size * 1.45)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { boxWidth = $0 }
            .background(alignment: .leading) {
                Text(text)
                    .font(.system(size: size, weight: weight))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .hidden()
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { textWidth = $0 }
            }
            .overlay(alignment: .leading) {
                if showsSliding && overflow > 0.5 {
                    Text(text)
                        .font(.system(size: size, weight: weight))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(colour)
                        .offset(x: offset)
                } else {
                    Text(text)
                        .font(.system(size: size, weight: weight))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(colour)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .clipped()
            .onChange(of: reduced) { _, _ in restart() }
            .onChange(of: overflow) { _, _ in restart() }
            .onChange(of: hovering) { _, _ in restart() }
            .onChange(of: text) { _, _ in restart() }
            .onDisappear { backTask?.cancel() }
            .accessibilityLabel(text)
    }

    private func restart() {
        backTask?.cancel()
        backTask = nil
        if slides {
            showsSliding = true
            // Start from the beginning again without animating back there,
            // then glide across and back while the pointer rests on the line.
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) { offset = 0 }
            let duration = max(1.1, Double(overflow) / 30)
            withAnimation(.timingCurve(0.77, 0, 0.175, 1, duration: duration).repeatForever(autoreverses: true)) {
                offset = -overflow
            }
            return
        }
        guard showsSliding else { return }
        if reduced || overflow <= 0.5 {
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) {
                offset = 0
                showsSliding = false
            }
            return
        }
        // Pointer gone: glide back from wherever the line is, then settle
        // into the resting ellipsis once it has reached the start.
        let back: TimeInterval = 0.24
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: back)) { offset = 0 }
        backTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled, !slides else { return }
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) { showsSliding = false }
        }
    }
}
