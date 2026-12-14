import Foundation

// Shield's rules for SoundCloud's ads, which the third-party list never
// reached. The audio ads between tracks come from SoundCloud's own API on
// its own site: the player asks api-v2.soundcloud.com/audio-ads before a
// track that carries ads, and the answer holds the ad's sound and its
// picture. Blocked, the request fails and the player takes the path it takes
// when there is no ad: the break is turned down and the track plays at
// once. It asks again before the next such track, one blocked request each
// time. The banners are slots filled by Aditude's bidding script
// (htlbid.com) and Google's ad manager, which Shield already blocks: what
// stayed was their box, SoundCloud's "Go ad-free" line over an empty slot,
// hidden here on SoundCloud alone. Aditude's script and AdsWizz's listener
// scripts, loaded only for ads, are blocked from SoundCloud's pages only:
// podcast players elsewhere fetch their episodes through AdsWizz and must
// keep working.

@MainActor
public enum SoundCloudRules {
    /// SoundCloud's sites, and in test runs the local stand-ins
    /// (`test.soundcloudHosts` in the test settings).
    public static var sites: [String] {
        let extra = Store.testing ? (Store.settings.stringArray(forKey: "test.soundcloudHosts") ?? []) : []
        return ["*soundcloud.com"] + extra.map { "*" + $0 }
    }

    /// The audio ads, and nothing else of the API.
    public static let audioAds = "^https?://api-v2\\.soundcloud\\.com(:[0-9]+)?/audio-ads"

    /// The banner boxes SoundCloud draws around an ad slot.
    public static let boxes = [".bannerAd"]

    public static var rules: [[String: Any]] {
        [
            ["trigger": ["url-filter": audioAds], "action": ["type": "block"]],
            [
                "trigger": ["url-filter": Shield.networkFilter(for: "adswizz.com"), "if-domain": sites],
                "action": ["type": "block"],
            ],
            [
                "trigger": ["url-filter": Shield.networkFilter(for: "htlbid.com"), "if-domain": sites],
                "action": ["type": "block"],
            ],
            [
                "trigger": ["url-filter": ".*", "if-domain": sites],
                "action": ["type": "css-display-none", "selector": boxes.joined(separator: ", ")],
            ],
        ]
    }
}
