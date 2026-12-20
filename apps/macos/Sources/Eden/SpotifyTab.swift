import WebKit

/// Only the tab already chosen by the sidebar player needs a look. A song
/// can change without the page navigating or even changing its title.
struct SpotifyTab: Equatable {
    let track: SpotifyTrack
    let hasToggle: Bool
    let previous: Bool
    let next: Bool

    private static func matches(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme?.lowercased() == "https" && url.host?.lowercased() == "open.spotify.com"
            && url.port == nil && url.user == nil && url.password == nil
    }

    @MainActor
    static func accepts(_ tab: Tab) -> Bool {
        !tab.shy && matches(tab.address) && matches(tab.built?.url)
    }

    @MainActor
    static func read(_ tab: Tab) async -> Self? {
        guard accepts(tab), let web = tab.built else { return nil }
        let generation = tab.loadGeneration
        let result = try? await web.callAsyncJavaScript(script, arguments: ["button": ""], in: nil, contentWorld: Web.world)
        guard !Task.isCancelled, tab.built === web, tab.loadGeneration == generation, accepts(tab),
              let info = result as? [String: Any], let title = info["title"] as? String, !title.isEmpty else { return nil }
        let covers = info["covers"] as? [String] ?? []
        let cover = covers.lazy.compactMap { SpotifyArtwork.url(from: $0) }.first
        return Self(track: SpotifyTrack(title: title, artist: info["artist"] as? String ?? "",
                                        artworkURL: cover?.absoluteString),
                    hasToggle: info["toggle"] as? Bool == true,
                    previous: info["previous"] as? Bool == true, next: info["next"] as? Bool == true)
    }

    /// Use the site's own buttons. Its audio can be outside the document,
    /// where the ordinary tab player can't find it to resume it.
    @MainActor
    static func send(_ command: SpotifyCommand, to tab: Tab) {
        guard accepts(tab), let web = tab.built else { return }
        let button: String
        switch command {
        case .previous: button = "skip-back"
        case .next: button = "skip-forward"
        case .pause:
            guard tab.noisy, !tab.stilled else { return }
            // Keep the row even if WebKit reports silence before the reply.
            tab.pausedWithSpotify = true
            tab.stilled = true
            button = "pause"
        case .play:
            guard tab.stilled, !tab.noisy, tab.pausedWithSpotify else { return }
            button = "play"
        }
        let generation = tab.loadGeneration
        web.callInSearch(script, arguments: ["button": button]) { [weak tab, weak web] result in
            guard let tab, let web, tab.built === web, tab.loadGeneration == generation,
                  tab.pausedWithSpotify, result as? Bool != true else { return }
            if command == .pause { tab.stilled = false }
        }
    }

    // Check the document again inside WebKit. Never take a cover or title
    // from the album being browsed elsewhere on the page.
    private static let script = """
    if (location.origin !== 'https://open.spotify.com') return false;
    function control(name) {
      const el = document.querySelector('button[data-testid="control-button-' + name + '"]');
      return el && !el.disabled && el.getAttribute('aria-disabled') !== 'true' ? el : null;
    }
    if (button) {
      const toggle = button === 'play' || button === 'pause';
      const el = control(toggle ? 'playpause' : button);
      if (!el || el.getAttribute('aria-busy') === 'true') return false;
      // A toggle clicked twice while buffering would cancel playback. Retry
      // only when the site reports a pause or shows its Play label again.
      // Compare labels rather than assuming the player is in English.
      const label = el.getAttribute('aria-label');
      if (button === 'pause') {
        window.__edenSpotifyPause = {playingLabel: label};
      } else if (button === 'play') {
        const pause = window.__edenSpotifyPause;
        if (!pause) return false;
        const now = performance.now();
        if (pause.sent != null) {
          const state = navigator.mediaSession?.playbackState;
          if (now - pause.sent < 1000 || state === 'playing' || (label && label === pause.playingLabel)) return false;
          if (state !== 'paused' && !(label && label === pause.pausedLabel)) return false;
        }
        pause.sent = now;
        pause.pausedLabel = label;
      }
      el.click();
      return true;
    }
    const meta = navigator.mediaSession?.metadata;
    const widget = document.querySelector('[data-testid="now-playing-widget"]')
                || document.querySelector('[data-testid="now-playing-bar"]');
    const text = el => el?.textContent.trim() || '';
    const title = meta?.title || text(widget?.querySelector('[data-testid="context-item-info-title"]'))
                || text(widget?.querySelector('[data-testid="context-item-link"], a[href*="/track/"], a[href*="/episode/"]'));
    if (!title) return null;
    const artist = meta?.artist || text(widget?.querySelector('[data-testid="context-item-info-artist"]'))
                || Array.from(widget?.querySelectorAll('a[href*="/artist/"]') || [], text).join(', ');
    const covers = Array.from(meta?.artwork || [], art => art.src);
    const image = widget?.querySelector('img[data-testid="cover-art-image"], [data-testid="cover-art-image"] img')
                || widget?.querySelector('img');
    if (image?.src) covers.push(image.currentSrc || image.src);
    return {title, artist, covers, toggle: !!control('playpause'), previous: !!control('skip-back'), next: !!control('skip-forward')};
    """
}
