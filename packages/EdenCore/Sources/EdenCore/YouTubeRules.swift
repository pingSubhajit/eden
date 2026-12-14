import Foundation

// Shield's rules for YouTube's ads (Shield.swift): requests its player makes
// for an ad, blocked like any tracker, and the sponsored tiles in its pages,
// hidden. The Mac app's YouTubeAds adds the scripts that skip what still
// plays.

public enum YouTubeRules {
    /// Shield's rules for YouTube: where its player reports ads and fetches
    /// them, never the video. Each path is anchored on YouTube's own hosts;
    /// Google's ad hosts that are third parties on YouTube are already in
    /// Shield's list (doubleclick.net, googlesyndication.com…).
    public static let paths = [
        "/api/stats/ads", "/pagead/", "/ptracking", "/get_midroll_info",
        "/youtubei/v1/player/ad_break", "/pcs/activeview",
    ]

    /// The ads YouTube puts in its own pages rather than in the player: the
    /// home grid's sponsored tiles, the masthead banner, the promoted cards in
    /// search results and beside a video. Each is a custom element YouTube
    /// uses only for an ad, matched by name, so a video's tile never is. A
    /// sponsored tile is an ordinary grid cell holding an ad slot: the cell
    /// goes with it, so the grid closes up rather than keeping a hole. A
    /// section goes only for the banner it holds as its own content.
    public static let tiles = [
        "ytd-rich-item-renderer:has(> #content > ytd-ad-slot-renderer)",
        "ytd-rich-item-renderer:has(ytd-ad-slot-renderer)",
        "ytd-rich-section-renderer:has(> #content > ytd-statement-banner-renderer)",
        "ytd-ad-slot-renderer", "ytd-in-feed-ad-layout-renderer", "ytd-display-ad-renderer",
        "ytd-promoted-sparkles-web-renderer", "ytd-promoted-video-renderer",
        "ytd-compact-promoted-video-renderer", "ytd-search-pyv-renderer",
        "ytd-banner-promo-renderer", "ytd-statement-banner-renderer",
        "ytd-video-masthead-ad-v3-renderer", "#masthead-ad",
        "ytd-companion-slot-renderer", "ytd-action-companion-ad-renderer",
        "ytd-player-legacy-desktop-watch-ads-renderer",
        // The mobile site's names for the same.
        "ytm-rich-item-renderer:has(> ad-slot-renderer)", "ad-slot-renderer",
        "ytm-promoted-sparkles-web-renderer", "ytm-companion-ad-renderer",
    ]

    /// Where the tiles are hidden: YouTube's sites, and in test runs the
    /// local stand-ins (`test.youtubeHosts` in the test settings).
    public static var sites: [String] {
        let extra = Store.testing ? (Store.settings.stringArray(forKey: "test.youtubeHosts") ?? []) : []
        return ["*youtube.com"] + extra.map { "*" + $0 }
    }

    public static func filter(path: String) -> String {
        "^https?://([^/]+\\.)?youtube\\.com" + path.replacingOccurrences(of: ".", with: "\\.")
    }

    public static var rules: [[String: Any]] {
        var rules: [[String: Any]] = paths.map { path in
            ["trigger": ["url-filter": filter(path: path)], "action": ["type": "block"]]
        }
        // The player's quality reports for an ad, never the video's own.
        rules.append([
            "trigger": ["url-filter": "^https?://([^/]+\\.)?youtube\\.com/api/stats/qoe\\?.*adformat="],
            "action": ["type": "block"],
        ])
        // Google's own ad paths and the video ads SDK, only from YouTube's
        // pages: other sites' players may need the SDK to play at all.
        let youtube = ["*youtube.com", "*youtube-nocookie.com"]
        for filter in ["^https?://([^/]+\\.)?google\\.com/pagead/", "^https?://imasdk\\.googleapis\\.com/"] {
            rules.append([
                "trigger": ["url-filter": filter, "if-domain": youtube],
                "action": ["type": "block"],
            ])
        }
        // The sponsored tiles and banners in YouTube's own pages.
        rules.append([
            "trigger": ["url-filter": ".*", "if-domain": sites],
            "action": ["type": "css-display-none", "selector": tiles.joined(separator: ", ")],
        ])
        return rules
    }
}
