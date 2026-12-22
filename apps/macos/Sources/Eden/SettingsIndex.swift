import EdenCore
import SwiftUI

// Every line of Settings, written down once.
//
// Settings › each section draws its groups from this list, and the ⌘F
// "Find a setting" field filters the same list, so a setting can't be on a
// page and missing from the search, or the other way round. Each line says
// which keys it reads and writes (the bench's `settings` verb answers with
// them, see Tests/settings_layout.py). The controls themselves are drawn in
// Settings.swift; what a merged control does to the old keys is here, on
// Preferences, so the switch and the bench write the same thing.

/// A titled group inside a section: a small heading with its icon, then
/// its rows in one card.
struct SettingsGroup: Identifiable {
    let id: String
    let page: SettingsPanel.Page
    let title: String
    let icon: String
}

/// One row of Settings.
struct SettingsItem: Identifiable {
    enum Kind {
        /// A control on the right of the row.
        case control
        /// A control wide enough to go under the words (pictures, long
        /// segmented choices).
        case wide
        /// No control: a feature that is always there, said so plainly.
        /// Only shown by the find field.
        case note
    }

    let id: String
    let group: String
    let icon: String
    let title: String
    /// One short line, under ~90 characters.
    let detail: String
    /// The rest of the story, behind the (i).
    var more: String? = nil
    /// The defaults keys the row reads and writes.
    var keys: [String] = []
    /// Other words someone might type for it.
    var words: [String] = []
    var kind: Kind = .control
    /// The row that makes this one count. It stands at the same level as
    /// every other row, and is only there while that one makes it count
    /// (see SettingsIndex.applies).
    var parent: String? = nil
    /// Only the find field shows it (moved to a menu, or always on).
    var findOnly = false

    var page: SettingsPanel.Page { SettingsIndex.group(group)?.page ?? .general }
}

enum SettingsIndex {
    // MARK: - groups

    static let groups: [SettingsGroup] = [
        .init(id: "browser", page: .general, title: "Your browser", icon: "globe.desk"),
        .init(id: "downloads", page: .general, title: "Downloads", icon: "arrow.down.circle"),

        .init(id: "theme", page: .appearance, title: "Light and dark", icon: "circle.lefthalf.filled"),
        .init(id: "window", page: .appearance, title: "Window", icon: "macwindow"),
        .init(id: "tablook", page: .appearance, title: "Tabs", icon: "textformat.size"),
        .init(id: "motion", page: .appearance, title: "Motion", icon: "wind"),

        .init(id: "newtabs", page: .tabs, title: "New tabs", icon: "plus.square"),
        .init(id: "memory", page: .tabs, title: "Memory", icon: "moon.zzz"),
        .init(id: "column", page: .tabs, title: "In the sidebar", icon: "number"),

        .init(id: "search", page: .browsing, title: "Searching", icon: "magnifyingglass"),
        .init(id: "links", page: .browsing, title: "Links", icon: "link"),
        .init(id: "reading", page: .browsing, title: "Reading mode", icon: "doc.plaintext"),
        .init(id: "video", page: .browsing, title: "Video", icon: "play.rectangle"),
        .init(id: "pages", page: .browsing, title: "Pages", icon: "doc.richtext"),

        .init(id: "arc", page: .spaces, title: "Coming from Arc?", icon: "arrow.down.forward.square"),
        .init(id: "spaces", page: .spaces, title: "Spaces and profiles", icon: "rectangle.3.group"),
        .init(id: "pins", page: .spaces, title: "Pins", icon: "pin"),
        .init(id: "opening", page: .spaces, title: "Opening and starting", icon: "command"),

        .init(id: "passwords", page: .passwords, title: "Your passwords", icon: "key"),
        .init(id: "apple", page: .passwords, title: "Apple Passwords", icon: "lock.rectangle.stack"),
        .init(id: "forms", page: .passwords, title: "Filling in forms", icon: "character.cursor.ibeam"),

        .init(id: "blocking", page: .privacy, title: "Blocking", icon: "shield"),
        .init(id: "permissions", page: .privacy, title: "Site permissions", icon: "checkmark.shield"),
        .init(id: "clear", page: .privacy, title: "Clear", icon: "trash"),

        .init(id: "mouse", page: .keyboard, title: "Mouse and trackpad", icon: "computermouse"),
        .init(id: "anywhere", page: .keyboard, title: "From any app", icon: "macwindow.on.rectangle"),

        .init(id: "updates", page: .about, title: "Updates", icon: "arrow.triangle.2.circlepath"),
        .init(id: "developer", page: .about, title: "Developer", icon: "hammer"),
    ]

    static func group(_ id: String) -> SettingsGroup? { groups.first { $0.id == id } }
    static func groups(of page: SettingsPanel.Page) -> [SettingsGroup] { groups.filter { $0.page == page } }
    static func items(in group: String) -> [SettingsItem] { items.filter { $0.group == group && !$0.findOnly } }

    // MARK: - rows

    static let items: [SettingsItem] = ([
        // General
        .init(id: "general.default", group: "browser", icon: "link.badge.plus",
              title: "Open links from other apps", detail: "Make Eden the browser Mail, Slack and the rest send links to",
              words: ["default browser"]),
        .init(id: "mail.webmail", group: "browser", icon: "envelope",
              title: "Email links open in", detail: "Webmail puts the recipients and message in the page address",
              more: "The service you pick receives the draft when you open an email link or use Send Feedback. A private tab opens the draft in another private tab. Choosing “Your mail app” leaves the macOS default unchanged. If Eden is still the default, it passes email links to another mail app.",
              keys: ["mail.webmail"], words: ["email", "mailto", "gmail", "mail", "outlook", "fastmail", "proton", "webmail", "compose"]),
        .init(id: "mail.default", group: "browser", icon: "envelope.badge",
              title: "Open email links from other apps", detail: "Write in your chosen webmail from anywhere on this Mac",
              more: "macOS asks you to confirm. To switch back, pick a different default email reader in Mail › Settings › General.",
              words: ["email", "mailto", "webmail", "default email", "handler"], parent: "mail.webmail"),
        .init(id: "general.welcome", group: "browser", icon: "door.left.hand.open",
              title: "Welcome to Eden", detail: "Go through setup again without closing your tabs",
              words: ["onboarding", "replay", "tour", "setup"]),
        .init(id: "general.import", group: "browser", icon: "square.and.arrow.down.on.square",
              title: "Bring things over", detail: "Bookmarks, history, passwords and extensions from another browser",
              more: "From another browser on this Mac, or from a file it exported. Nothing leaves your Mac.",
              words: ["import", "chrome", "safari", "arc", "migrate"]),
        .init(id: "sync", group: "browser", icon: "arrow.triangle.2.circlepath",
              title: "Sync with iCloud", detail: "Open tabs, history, spaces, pins and settings, on your Macs, iPhone and iPad",
              more: "Through your own private iCloud database, with the same Apple Account on each device. Each profile syncs on its own; your iPhone and iPad have the Personal one. Never your passwords, cookies, sign-ins or private tabs. No server of ours.",
              keys: [Sync.onKey], words: ["sync", "icloud", "cloudkit", "other mac", "devices", "mac", "iphone", "ipad", "tabs"]),
        .init(id: "sync.layouts", group: "browser", icon: "clock.arrow.circlepath",
              title: "Layout backups", detail: "Save a daily copy in iCloud or recover tabs and spaces from another Mac",
              more: "Off until you turn it on. Restoring makes new profiles and leaves the ones you have alone.",
              words: ["backup", "restore", "icloud", "recover", "lost tabs", "pins", "spaces", "profiles"]),
        .init(id: "handoff", group: "browser", icon: "laptopcomputer.and.iphone",
              title: "Hand off pages to your other devices", detail: "Pick up the page in front on your iPhone, iPad or another Mac",
              more: "With Handoff, the address and title of the tab in front go to the devices signed in to your Apple Account, through Apple, while Eden is in front: Eden there, or its browser, opens the page. Never a private tab. A page handed over from another device opens here whether this is on or not. Handoff itself is in System Settings › General › AirDrop & Handoff.",
              keys: ["handoff"], words: ["handoff", "continuity", "iphone", "ipad", "other devices", "continue"]),
        .init(id: "quit.confirm", group: "browser", icon: "power",
              title: "Confirm before quitting", detail: "Ask before ⌘Q or Quit Eden closes the browser",
              keys: ["quit.confirm"], words: ["quit", "cmd q"]),
        .init(id: "downloads.folder", group: "downloads", icon: "folder",
              title: "Save to", detail: "", keys: ["downloads"], words: ["download folder"]),
        .init(id: "downloads.ask", group: "downloads", icon: "questionmark.folder",
              title: "Ask where to save each file", detail: "A save sheet for every download",
              keys: ["downloads.ask"]),
        .init(id: "downloads.button", group: "downloads", icon: "arrow.down.to.line",
              title: "Always show the downloads button", detail: "Off, it shows only while a file comes in",
              keys: ["downloads.button"]),
        .init(id: "downloads.twice", group: "downloads", icon: "doc.on.doc",
              title: "Warn before downloading a file again", detail: "Ask first when a file is already in Downloads",
              more: "A file still downloading is shown in Downloads instead of starting again. Not with Ask where to save on, whose sheet already asks, nor in private windows.",
              keys: ["downloads.twice"], words: ["duplicate", "twice", "again", "already downloaded", "copy"]),
        .init(id: "downloads.open", group: "downloads", icon: "tray.and.arrow.down",
              title: "Open Downloads", detail: "From its button, ⇧⌘J and History › Downloads",
              more: "In a tab, as the side panel's card floating by the downloads button, or in the side panel beside the page.",
              keys: ["downloads.open"], words: ["downloads window", "popover", "side panel"]),

        // Appearance
        .init(id: "look", group: "theme", icon: "circle.lefthalf.filled",
              title: "Appearance", detail: "Light, dark, or whatever the Mac is doing. Pages follow it too",
              keys: ["look"], words: ["dark mode", "light mode", "theme", "system"], kind: .wide),
        .init(id: "pages.dusk", group: "theme", icon: "moon",
              title: "Darken pages that stay light", detail: "Pages with no dark look of their own are darkened too",
              more: "Sites with a dark look of their own already follow it. ⇧⌘D for the site you're on, ⌥⇧⌘D to pause everywhere.",
              keys: ["pages.dusk"], words: ["dark", "dusk", "night"], parent: "look"),
        .init(id: "inspector.chrome", group: "theme", icon: "paintpalette",
              title: "Chrome's colors in the Web Inspector",
              detail: "A flat tab strip, and DevTools' colors for the row and the code",
              more: "Off, the inspector is left as it comes. The panels and the tools stay Web Inspector's.",
              keys: ["inspector.chrome"], words: ["devtools", "inspect", "console", "chrome"]),
        .init(id: "inspector.dark", group: "theme", icon: "moon.stars",
              title: "Keep the Web Inspector dark", detail: "The tools stay dark while Eden is light",
              more: "Off, it follows Appearance. Chrome's colors, when they're on, follow this too.",
              keys: ["inspector.dark"], words: ["devtools", "inspect", "console", "dark"], parent: "look"),
        .init(id: "sidebar.position", group: "window", icon: "sidebar.left",
              title: "Sidebar", detail: "The column of tabs, on the left or the right of the window",
              keys: ["sidebar.position"],
              words: ["sidebar", "vertical tabs", "column", "left", "right", "position", "side"], kind: .wide),
        .init(id: "sidebar.hides", group: "window", icon: "sidebar.squares.left",
              title: "Hide the column until the pointer reaches the edge", detail: "The page takes the whole window; ⌘S keeps the tabs out",
              keys: ["sidebar.hides"], words: ["auto hide", "sidebar"], parent: "sidebar.position"),
        .init(id: "layout.cards", group: "window", icon: "rectangle.inset.filled",
              title: "The page as a card", detail: "A little room around the page, with rounded corners",
              more: "Off, the page reaches the edges of the window.",
              keys: ["layout.cards"], words: ["edge to edge", "rounded", "margin"], kind: .wide, parent: "sidebar.position"),
        .init(id: "window.glass", group: "window", icon: "square.on.square.intersection.dashed",
              title: "Glass", detail: "See what’s behind the window, blurred, through the sidebar and frame",
              more: "Glass takes the space’s colour. With Spaces on, adjust transparency and grain in the space’s Colour menu. Glass turns off in full screen and with Reduce Transparency.",
              keys: ["window.glass"], words: ["translucent", "transparent", "blur", "frosted", "vibrancy", "see through"]),
        .init(id: "window.glass.pages", group: "window", icon: "doc.on.doc",
              title: "Pages on the glass", detail: "Show glass where a page leaves its background clear",
              more: "Most sites paint their own background. When Eden darkens a page, white backgrounds can show the glass too. Private pages stay solid.",
              keys: ["window.glass.pages"], words: ["transparent", "see through", "extension"], parent: "window.glass"),
        .init(id: "window.glass.style", group: "window", icon: "drop",
              title: "Glass style", detail: "Frosted or the Mac’s Liquid Glass",
              keys: ["window.glass.style"], words: ["liquid glass", "frosted"], parent: "window.glass"),
        .init(id: "window.glass.clear", group: "window", icon: "circle.lefthalf.filled",
              title: "Transparency", detail: "From tinted to clear glass",
              keys: ["window.glass.clear"], words: ["tint", "opacity"], parent: "window.glass"),
        .init(id: "window.glass.grain", group: "window", icon: "circle.dotted",
              title: "Grain", detail: "A fine speckle over the glass",
              keys: ["window.glass.grain"], words: ["noise", "texture"], parent: "window.glass"),
        .init(id: "address.paneToolbars", group: "window", icon: "rectangle.split.2x1",
              title: "A toolbar on each page in Split View", detail: "Each page has its own address bar, Back, Forward, Reload and Close buttons",
              more: "Click an address to edit it. ⌘L edits the address of the page in focus.",
              keys: ["address.paneToolbars"], words: ["pane", "split view", "toolbar", "address bar", "stop"]),
        .init(id: "split.controls", group: "window", icon: "cursorarrow",
              title: "Controls over a page in Split View", detail: "Move, separate or close the page under the pointer",
              more: "Shown when the pages don’t have their own toolbars.",
              keys: ["split.controls"], words: ["pane", "split view", "hover", "detach"]),
        .init(id: "sidebar.roomy", group: "tablook", icon: "textformat.size.larger",
              title: "Roomier tabs", detail: "Taller rows and larger titles in the column",
              keys: ["sidebar.roomy"], words: ["bigger", "larger", "text size", "accessibility"], parent: "sidebar.position"),
        .init(id: "sidebar.player", group: "tablook", icon: "play.circle",
              title: "What's playing in other tabs", detail: "At the foot of the sidebar, to pause it, play it again or go to it",
              more: "A tab playing sound while you're on another one shows above the sidebar's foot.",
              keys: ["sidebar.player"], words: ["media", "music", "now playing", "pause", "player", "sound", "audio"], parent: "sidebar.position"),
        .init(id: SpotifyPlayer.settingKey, group: "tablook", icon: "music.note",
              title: "Spotify in the sidebar", detail: "Show the song playing in a Spotify tab or the Spotify app",
              more: "Pause, play, skip or go back. Click the song to go to its tab or app. Only the desktop app needs Automation access. Private tabs keep the plain player.",
              keys: [SpotifyPlayer.settingKey], words: ["music", "now playing", "song", "track", "player", "pause", "play", "automation"],
              parent: "sidebar.player"),
        .init(id: SpotifyRowStyle.key, group: "tablook", icon: "rectangle.portrait",
              title: "Spotify row", detail: "One thin line, or two lines with the album cover",
              more: "Album art fetches the cover from Spotify’s image server. Thin shows the song and artist beside the tab or app icon.",
              keys: [SpotifyRowStyle.key], words: ["album art", "artwork", "cover", "thin", "compact"],
              kind: .wide, parent: SpotifyPlayer.settingKey),
        .init(id: "glyph", group: "tablook", icon: "app",
              title: "Tabs show", detail: "Beside the title, and on a pinned square",
              keys: ["glyph"], words: ["favicon", "icons", "letters"]),
        .init(id: "tabs.reading", group: "tablook", icon: "text.line.first.and.arrowtriangle.forward",
              title: "Show how far you've read", detail: "The tab you're on fills with grey as you scroll down",
              keys: ["tabs.reading"], words: ["progress", "scroll"]),
        .init(id: "tabs.give", group: "tablook", icon: "hand.point.up.left",
              title: "Tabs give when pressed", detail: "A tab sinks a little under the pointer, as in Arc",
              keys: ["tabs.give"], words: ["press", "animation", "bounce"]),
        .init(id: "motion.light", group: "motion", icon: "leaf",
              title: "Save power in Low Power Mode", detail: "Simpler motion while saving power or running hot; idle tabs sleep sooner in Low Power Mode",
              more: "In Low Power Mode, or while the Mac runs hot. Pages are left as they are.",
              keys: [Motion.lightKey], words: ["battery", "animations", "motion"]),
        .init(id: DownloadFlight.settingKey, group: "motion", icon: "arrow.down.circle",
              title: "Animate downloads", detail: "The file icon flies from your click into Downloads. A check appears when it’s saved.",
              more: "With the sidebar hidden, the icon lands at the window’s edge. Reduce Motion and Reduce animations skip this effect.",
              keys: [DownloadFlight.settingKey], words: ["finder", "animation", "fly", "checkmark", "motion"]),
        .init(id: "motion.instant", group: "motion", icon: "bolt",
              title: "Reduce animations", detail: "Switching tabs, spaces and panels happens at once, without sliding or fading",
              more: "For Eden alone, whatever Reduce Motion in System Settings says. The tab ⌘1–⌘9 picks is lit at once, and the page shows at once.",
              keys: [Motion.instantKey], words: ["animations", "motion", "instant", "faster", "reduce motion", "transitions"]),

        // Tabs
        .init(id: "tabs.newPlace", group: "newtabs", icon: "arrow.right.to.line",
              title: "New tab position", detail: "Where a link or ⌘T's new tab goes in the row",
              more: "After current puts a link you ⌘-click right after its page; ⌘T's new tab and a page a link opens in front go at the end. Pins stay first; a link from a group stays in it.",
              keys: ["tabs.newPlace"], words: ["new tab", "order"]),
        .init(id: "tabs.frontBeside", group: "newtabs", icon: "arrow.turn.down.right",
              title: "Links opened in front go beside their page", detail: "A link that opens a new tab lands right after the tab it came from",
              more: "In the order you click them, as ⌘-clicks do, while you go back and forth between the page and the tabs it opened. Going to any other tab starts again right after the page.",
              keys: ["tabs.frontBeside"], words: ["target blank", "new tab", "order", "next to", "opener", "link"], parent: "tabs.newPlace"),
        .init(id: "tabs.closeGoesBack", group: "newtabs", icon: "arrow.uturn.backward",
              title: "Closing a tab goes back to the one before", detail: "Otherwise you land on the tab beside it",
              more: "The tab you viewed last in this space, as ⌃Tab would take you. The other half of a Split View stays first. A pin put down or a tab in a group put away always goes back, and with nowhere to go the window shows nothing in front.",
              keys: ["tabs.closeGoesBack"], words: ["close", "previous tab", "recent"]),
        .init(id: "tabs.switcherBehindFirst", group: "newtabs", icon: "rectangle.stack",
              title: "⌃Tab goes to a link opened behind", detail: "Otherwise a quick ⌃Tab goes back to the tab you were on before",
              more: "A link you ⌘-click, middle-click or open with Open Link in New Tab comes right after the page in the ⌃Tab switcher, the newest first. Off, it comes after the tab you were on before.",
              keys: ["tabs.switcherBehindFirst"], words: ["ctrl tab", "switcher", "background", "recent", "new tab"]),
        .init(id: "tabs.switcherLeavesOutPins", group: "newtabs", icon: "pin.slash",
              title: "The ⌃Tab switcher leaves out pinned tabs", detail: "Otherwise pinned tabs appear alongside regular tabs",
              more: "When on, pinned tabs stay in their places and do not appear in the ⌃Tab switcher grid. Off, the switcher includes pinned tabs that are awake or in front.",
              keys: ["tabs.switcherLeavesOutPins"], words: ["ctrl tab", "switcher", "pins", "pinned", "exclude"]),
        .init(id: "tabs.lazy", group: "newtabs", icon: "hourglass",
              title: "Load background tabs when you go to them", detail: "A link opened behind the page waits until you go to its tab",
              more: "With ⌘-click, the middle button, or a batch of links from another app. ⇧⌘-click still takes you there at once.",
              keys: ["tabs.lazy"], words: ["lazy", "background"]),
        .init(id: "tabs.popupWindows", group: "newtabs", icon: "macwindow.on.rectangle",
              title: "Open sized pop-ups in small windows", detail: "A site asking for a window at its own size gets one, not a tab",
              more: "A call, a sign-in or a chat asking for a window its size gets one, as in Safari. Pop-up blocking still applies.",
              keys: ["tabs.popupWindows"], words: ["popup", "pop-up", "window"]),
        .init(id: "tabs.memory", group: "memory", icon: "memorychip",
              title: "Show tab memory on hover", detail: "Rest the pointer on a tab for a second to see its page process’s memory use",
              more: "Pages can share a process, so two tabs can show the same number. Sleeping and empty tabs keep their titles.",
              keys: ["tabs.memory"], words: ["ram", "process", "memory usage", "hover"]),
        .init(id: "tabs.sleep", group: "memory", icon: "moon.zzz",
              title: "Sleep tabs you aren't using", detail: "A resting tab lets its page go and comes back where you left it",
              more: "Pinned tabs, sound, calls and anything typed stay awake. Right-click a site's card to keep it awake.",
              keys: ["tabs.sleep", SleepPace.key], words: ["memory", "discard", "suspend", "ram"], kind: .wide),
        .init(id: "tabs.close.after", group: "memory", icon: "timer",
              title: "Close tabs you leave alone", detail: "Pinned, named and grouped tabs stay. ⇧⌘T brings one back",
              more: "Counted from when you last left the tab, while Eden is quit too. Private tabs, sound, calls and anything typed stay.",
              keys: ["tabs.close.after"], words: ["auto close", "archive", "clean up"]),
        .init(id: "tabs.shortcuts", group: "column", icon: "command",
              title: "Show tab numbers while ⌘ is held", detail: "Which tab each ⌘1–9 selects",
              keys: ["tabs.shortcuts"], words: ["numbers", "shortcut"]),
        .init(id: "tabs.pullRequestStatus", group: "column", icon: "arrow.triangle.branch",
              title: "Show GitHub pull request status on tabs", detail: "An icon beside the title shows if a pull request is open, a draft, merged or closed",
              more: "Eden reads the header of the open page on github.com without making another request. If the header is missing or unclear, no icon appears.",
              keys: ["tabs.pullRequestStatus"], words: ["github", "PR", "merged", "draft", "closed"]),

        // Browsing
        .init(id: "search.engine", group: "search", icon: "magnifyingglass",
              title: "Search with", detail: "Where words that aren't an address go",
              keys: ["search.engine", "search.custom"], words: ["google", "duckduckgo", "engine", "kagi", "bing"]),
        .init(id: "search.shift", group: "search", icon: "shift",
              title: "Shift-Return searches with", detail: "Off: Shift-Return does what Return does",
              more: "A second engine one key away: Return asks your default, Shift-Return asks this one, with exactly what you typed.",
              keys: ["search.shift", "search.shiftCustom"], words: ["shift enter", "second engine", "alternate", "google", "perplexity"]),
        .init(id: "search.suggest", group: "search", icon: "text.magnifyingglass",
              title: "Suggestions from your search engine", detail: "What you type is sent to your engine as you type",
              more: "Its suggestions show under the address field. Never from a private tab, and never an address.",
              keys: ["search.suggest"], words: ["autocomplete", "suggest"]),
        .init(id: "search.keywords", group: "search", icon: "character.cursor.ibeam",
              title: "Site shortcuts", detail: "A word before your search sends it to that site: \"yt cats\"",
              keys: ["search.keywords"], words: ["keyword", "bang"]),
        .init(id: "links.little.tabs", group: "links", icon: "arrow.right.square",
              title: "Go to a tab that has the page", detail: "A link from another app to a page open in a tab goes there, not to a small window",
              keys: ["links.little.tabs"], words: ["switch to tab", "already open", "duplicate", "mini window", "small window"]),
        .init(id: "reader.twins", group: "reading", icon: "doc.text",
              title: "Read the site's own Markdown", detail: "When a page has a Markdown copy, reading mode shows that",
              more: "⇧⌘R shows a page's article alone, in clean type. Most docs sites publish a Markdown copy; nothing in it can run, its text is escaped.",
              keys: ["reader.twins"], words: ["markdown", "reader"]),
        .init(id: "reader.follows", group: "reading", icon: "circle.righthalf.filled",
              title: "Reading mode follows light and dark", detail: "In a dark window the article is light on dark",
              more: "A small switch in its corner makes an article light, dark or as the window is, kept for the next one.",
              keys: ["reader.follows"], words: ["reader", "dark"]),
        .init(id: "float.style", group: "video", icon: "pip",
              title: "The floating video", detail: "Eden's own window, or macOS's picture in picture",
              more: "Eden's window floats a video without a click and keeps its page alive in it. Picture in picture is the one Safari uses, with the system's controls.",
              keys: ["float.style"], words: ["pip", "picture in picture", "mini player"]),
        .init(id: "float.own", group: "video", icon: "pip.exit",
              title: "Float the video on its own", detail: "A playing video comes out when you leave its tab, or Eden",
              more: "It goes back into its tab when you return, and stays put while its window is still in view on another screen. ⇧⌘P still floats one by hand.",
              keys: ["float.leave", "float.away"], words: ["pip", "picture in picture", "switch apps"], kind: .wide),
        .init(id: "float.minimize", group: "video", icon: "minus.circle",
              title: "Minimize the floating video", detail: "A button tucks the floating video small. The same button brings it back",
              keys: ["float.minimize"], words: ["minimize", "pip", "collapse", "small"]),
        .init(id: "media.click", group: "video", icon: "play.slash",
              title: "Videos wait for a click", detail: "Videos don't start by themselves, even without sound",
              keys: [Preferences.waitsKey], words: ["autoplay", "auto-play"]),
        .init(id: "fullscreen.escapeTwice", group: "video", icon: "escape",
              title: "Press Esc twice to leave full screen", detail: "The first press shows a reminder, as in Arc",
              keys: ["fullscreen.escapeTwice"], words: ["escape", "full screen"]),
        .init(id: "fullscreen.keepsWindow", group: "video", icon: "macwindow",
              title: "Keep the window in use during full screen", detail: "Its tabs stay in reach on its own desktop while a video plays on another",
              keys: ["fullscreen.keepsWindow"], words: ["full screen", "desktop", "space", "video"]),
        .init(id: "translate.target", group: "pages", icon: "translate",
              title: "Translation language", detail: "Pages are translated on this Mac",
              keys: ["translate.target"], words: ["translate", "language"]),
        .init(id: "pageZoom", group: "pages", icon: "plus.magnifyingglass",
              title: "Page zoom", detail: "Where every site starts. ⌘+ and ⌘− are kept for each site",
              keys: ["pageZoom"], words: ["zoom", "size", "scale"]),
        .init(id: "pages.capture", group: "pages", icon: "camera.viewfinder",
              title: "Capture pages", detail: "Capture… in the View menu copies an area, an element or the whole page",
              more: "Drag across an area, click an element, or choose Whole Page; Esc cancels. The picture is copied and saved as a PNG in your downloads folder, and goes nowhere else.",
              keys: ["pages.capture"], words: ["screenshot", "capture", "snapshot", "picture", "png", "arc"]),
        .init(id: "sites.styles", group: "pages", icon: "paintbrush",
              title: "Your own style for a site", detail: "Use View › Edit Site Style… to change how a site looks with CSS",
              more: "Edits apply to every page of the site as you type. Private tabs use saved styles but can’t edit them.",
              keys: ["sites.styles"], words: ["boost", "boosts", "css", "style", "stylesheet", "customize", "custom css", "theme"], findOnly: true),
        .init(id: "find.center", group: "pages", icon: "magnifyingglass",
              title: "Center matches when finding", detail: "⌘F scrolls off-screen matches to the middle and marks the current one in a yellow bubble",
              keys: ["find.center"], words: ["find", "cmd f", "center", "middle", "scroll", "animation"]),
        .init(id: "pages.120", group: "pages", icon: "speedometer",
              title: "Pages at 120 Hz", detail: "Smoother scrolling on screens that can. On power spares the battery",
              more: "Animations and scrolling in pages at up to 120 frames a second, instead of 60 as in Safari.",
              keys: ["pages.120.mode", "pages.120"], words: ["promotion", "frame rate", "fps", "smooth", "120"]),

        // Spaces & Pins
        .init(id: "arc.setup", group: "arc", icon: "wand.and.stars",
              title: "Set Up Like Arc", detail: "Tabs on the left, and spaces",
              more: "Undo puts back what you had.",
              words: ["arc", "the browser company"]),
        .init(id: "arc.import", group: "arc", icon: "square.and.arrow.down",
              title: "Bring Arc's spaces and pins over", detail: "Your spaces, pinned tabs and folders, read from Arc on this Mac",
              words: ["arc", "import"]),
        .init(id: "spaces", group: "spaces", icon: "square.stack.3d.up",
              title: "Spaces", detail: "Separate sets of tabs, switched with ⌃1–⌃9 or a swipe",
              more: "Each space can be signed in where the others are or start afresh. Mission Control's own ⌃1–⌃9, if you turned them on, take those keys first.",
              keys: ["spaces"], words: ["workspaces", "profiles"]),
        .init(id: "profiles", group: "spaces", icon: "person.2",
              title: "Profiles", detail: "Spaces with their own sign-ins and history",
              more: "In windows of their own, unless Profiles in one window is on. Extensions, passwords and settings are shared.",
              words: ["profile", "accounts", "work", "personal"]),
        .init(id: "profiles.oneWindow", group: "spaces", icon: "macwindow",
              title: "Profiles in one window", detail: "Every profile's spaces in one window, switched in place",
              more: "Choosing a space of another profile brings that profile's window into this one's place, so each keeps its own sign-ins. Closing it closes them all.",
              keys: ["profiles.oneWindow"], words: ["arc", "profiles", "single window", "merge"], parent: "profiles"),
        .init(id: "spaces.links", group: "spaces", icon: "arrow.triangle.branch",
              title: "Send links to a space", detail: "Links to sites you choose open in their space, with its sign-ins",
              more: "Links from other apps, and links a page in another space opens in a new tab. A site includes its subdomains. Typed addresses, links followed in their own tab and private tabs stay where they are. Right-click a tab to send its site to the space it is in.",
              keys: [SpaceRoutes.key, SpaceRoutes.rulesKey],
              words: ["arc", "air traffic control", "route", "routing", "rules", "domain", "site", "open in space", "default space", "links from other apps"],
              parent: "spaces"),
        .init(id: "pins.commandNewTab", group: "pins", icon: "command",
              title: "⌘-click on a pin opens a new tab",
              detail: "Opens a tab at the pin's site, or moves a wandered page to loose tabs",
              more: "As in Arc: ⌘-clicking a pin opens a new tab at its address; on a pin that has wandered from its page, the wandered page is kept in loose tabs and the pin gets a fresh tab at home. Off, ⌘-click adds the pin to your tab selection.",
              keys: ["pins.commandNewTab"],
              words: ["command click", "cmd click", "pinned", "arc", "selection", "multi select"]),
        .init(id: "pins.linksNewTab", group: "pins", icon: "arrow.up.forward.square",
              title: "Links from pinned tabs open in a new tab",
              detail: "A link clicked in a pin opens among the loose tabs, and the pin stays on its page",
              more: "Includes pins in folders and links to the pin's own site. Forms, sign-ins and jumps within a page stay in the pin. Off, links to other sites open in a peek.",
              keys: ["pins.linksNewTab"],
              words: ["pinned", "pinned folder", "links", "new tab", "pin stays", "open links"]),
        .init(id: "start.fresh", group: "opening", icon: "sunrise",
              title: "Start with a fresh window", detail: "Pins, groups and named tabs come back; last time's others don't",
              keys: [Preferences.freshKey], words: ["restore", "session", "startup"]),

        // Passwords
        .init(id: "passwords.open", group: "passwords", icon: "key.viewfinder",
              title: "Your passwords", detail: "In the macOS keychain, shown with Touch ID", words: ["keychain"]),
        .init(id: "passwords.save", group: "passwords", icon: "square.and.arrow.down",
              title: "Offer to save passwords", detail: "Asked once per site, never again for a site you refuse",
              keys: ["passwords.save"], words: ["save password"]),
        .init(id: "passwords.fill", group: "passwords", icon: "rectangle.and.pencil.and.ellipsis",
              title: "Fill in sign-ins", detail: "Click a sign-in box and your accounts for the site hang from it",
              keys: ["passwords.fill"], words: ["autofill", "login"]),
        .init(id: "passwords.messages", group: "passwords", icon: "message",
              title: "Offer codes from Messages", detail: "Choose a code suggested by macOS to fill a verification field",
              more: "In regular tabs on HTTPS sites. Eden doesn’t read your conversations. For SMS, the text must arrive in Messages on this Mac.",
              keys: ["passwords.messages"], words: ["iMessage", "SMS", "OTP", "2FA", "autofill", "verification code"],
              parent: "passwords.fill"),
        .init(id: "passkeys", group: "passwords", icon: "person.badge.key",
              title: "Offer passkeys", detail: "Touch ID or an iCloud passkey, on sites that offer one",
              keys: ["passkeys"], words: ["webauthn", "touch id"]),
        .init(id: "passwords.apple", group: "apple", icon: "applelogo",
              title: "Passwords from Apple's Passwords app", detail: "Your Passwords app's accounts and verification codes under their box. Unofficial",
              more: "Eden talks to the helper Apple made for its Chrome extension, as that extension. Never in private tabs.",
              keys: ["passwords.apple"], words: ["icloud keychain", "apple"]),
        .init(id: "passwords.apple.save", group: "apple", icon: "square.and.arrow.down",
              title: "Save new passwords to Apple Passwords",
              detail: "Offer to save new accounts on HTTPS sites when connected",
              more: "With Offer to save passwords on, Eden asks before saving a new account.",
              keys: ["passwords.apple.save"], words: ["save password", "icloud keychain", "destination"],
              parent: "passwords.apple"),
        .init(id: "contacts.fill", group: "forms", icon: "person.crop.rectangle",
              title: "Fill in your contact details", detail: "Your card in Contacts under name, email, phone and address boxes",
              more: "A click fills the rest of the form's empty boxes too. Only your own card is read, and macOS asks first.",
              keys: ["contacts.fill"], words: ["autofill", "address", "email", "phone", "name", "contacts", "me card"]),

        // Privacy
        .init(id: "shield", group: "blocking", icon: "shield.lefthalf.filled",
              title: "Block ads and trackers", detail: "Third parties whose only job is to watch, and YouTube's ads",
              more: "Add a site and its subdomains to the exceptions below or use the site card. You can also add your own filters here.",
              keys: ["shield", "shield.custom"], words: ["adblock", "ad blocker", "ads", "youtube", "allowlist", "exceptions", "custom filters", "filter lists", "subscriptions", "easylist"]),
        .init(id: "sites.keep", group: "blocking", icon: "eye.slash",
              title: "Prevent cross-site tracking", detail: "As in Safari. Private tabs keep it on",
              more: "Off, sites you rarely open keep their sign-ins, and trackers inside other sites can follow you across them again, as in Chrome.",
              keys: ["sites.keep"], words: ["itp", "cookies", "tracking"]),
        .init(id: "privacy.clickIDs", group: "blocking", icon: "scissors",
              title: "Remove click trackers from links", detail: "gclid, fbclid and the like go before the page loads. Private tabs always",
              more: "The IDs an ad network adds to a link so the site can tell whose click it was. Campaign tags (utm_) stay, as in Safari.",
              keys: ["privacy.clickIDs"], words: ["gclid", "fbclid", "click id", "link tracking", "tracking parameters"]),
        .init(id: "privacy.gpc", group: "blocking", icon: "hand.raised",
              title: "Tell sites not to sell or share your data", detail: "Global Privacy Control, with every request. Private tabs always",
              more: "Sends Sec-GPC: 1, which some laws make a site honour.",
              keys: ["privacy.gpc"], words: ["gpc", "do not sell", "do not track", "dnt", "global privacy control"]),
        .init(id: "network.captivePortal", group: "blocking", icon: "wifi.exclamationmark",
              title: "Notice Wi-Fi sign-ins", detail: "Check captive.apple.com over HTTP and 8.8.8.8 over HTTPS to offer a login page",
              more: "Eden checks when Wi-Fi changes, when a site fails to load in a regular tab, and after a page loads while sign-in is offered. Checks never include the address you visited. The login page opens in a fresh private tab. Only that sign-in can prompt a check from a private tab.",
              keys: [Preferences.captivePortalKey], words: ["wifi", "wi-fi", "captive", "portal", "hotspot", "login", "sign in", "gateway"]),
        .init(id: "notifications.ask", group: "permissions", icon: "bell.badge",
              title: "Let sites ask to send notifications", detail: "Only a site you allow reaches your Mac's notifications",
              keys: ["notifications.ask"], words: ["notifications", "alerts", "push"]),
        .init(id: "privacy.forget", group: "permissions", icon: "arrow.uturn.backward.circle",
              title: "Camera, microphone, location and notifications", detail: "What each site was allowed or refused",
              words: ["permissions", "camera", "microphone", "location", "reset"]),
        .init(id: "privacy.appSites", group: "permissions", icon: "arrow.up.forward.app",
              title: "Sites allowed to open apps", detail: "Remove a choice to ask again next time",
              more: "Each choice covers one site and one app. Private tabs ask separately and forget their choices when you close them.",
              keys: ["privacy.appSites"], words: ["external apps", "permissions", "open links", "always allow"]),
        .init(id: "clear.history", group: "clear", icon: "clock.arrow.circlepath",
              title: "History", detail: "Choose how far back to clear", words: ["clear history", "hour", "today", "week", "time range"]),
        .init(id: "clear.cookies", group: "clear", icon: "person.crop.circle.badge.xmark",
              title: "Cookies and sign-ins", detail: "Signs you out of every site", words: ["cookies", "sign out"]),
        .init(id: "clear.cache", group: "clear", icon: "internaldrive",
              title: "Cache", detail: "Only what was fetched to draw pages", words: ["clear cache", "empty caches", "cache storage"]),

        // Keyboard & Mouse
        .init(id: "links.peek", group: "mouse", icon: "eye",
              title: "Peek at a link", detail: "Its page opens in a panel over the one you're reading",
              more: "Escape puts it away; the other button keeps it as a tab. Each tab keeps its own peek, back when you return to the tab.",
              keys: ["links.peek", "links.peekClick"], words: ["preview", "shift click", "middle click", "middle-click", "peek", "keep peek", "switch tabs"]),
        .init(id: "autoscroll", group: "mouse", icon: "arrow.up.and.down.circle",
              title: "Scroll with the middle button", detail: "Click the wheel, then move the mouse to scroll, as on Windows",
              keys: ["autoscroll"], words: ["middle click", "autoscroll", "wheel"]),
        .init(id: "swipe.history", group: "mouse", icon: "hand.draw",
              title: "Hold a swipe to pick from history", detail: "Keep your fingers down after a swipe back to pick a page",
              more: "Swipe back or forward and keep your fingers down: the pages that way appear, and moving up or down picks one.",
              keys: ["swipe.history"], words: ["gesture", "trackpad", "back"]),
        .init(id: "launcher.on", group: "anywhere", icon: "rectangle.and.text.magnifyingglass",
              title: "Open the address field from any app", detail: "A key of your own raises it over the app you're in, as Spotlight does",
              more: "Return opens what you typed in a new tab of Eden's window in front, or goes to the tab that already has it, and brings Eden forward. Escape, a click outside or the key again puts it away and leaves you where you were. With a window of Eden's in front, the key is left to the page: ⌘L is the field there.",
              keys: ["launcher.on", "launcher.key"],
              words: ["spotlight", "launcher", "global", "hotkey", "shortcut", "quick search", "raycast", "alfred", "anywhere"]),
        .init(id: "launcher.key", group: "anywhere", icon: "keyboard",
              title: "Key", detail: "Press it in any app to bring the address field up",
              keys: ["launcher.key"], words: ["hotkey", "global shortcut", "shift command space"], parent: "launcher.on"),

        // About
        .init(id: "updates.version", group: "updates", icon: "arrow.down.app",
              title: "Updates", detail: "Checked every hour on its own", words: ["version", "update"]),
        .init(id: "updates.auto", group: "updates", icon: "arrow.triangle.2.circlepath",
              title: "Install updates on its own", detail: "Off, Eden tells you and waits for Install",
              keys: [Updater.installKey], words: ["automatic updates"]),
        .init(id: "about.feedback", group: "updates", icon: "envelope",
              title: "Found something wrong?", detail: "Opens a draft with the version already in it", words: ["bug", "feedback", "report"]),
        .init(id: "about.notes", group: "updates", icon: "sparkles",
              title: "What's new", detail: "Every version's notes, newest first", words: ["release notes", "changelog"]),
        .init(id: "developer.local", group: "developer", icon: "chevron.left.forwardslash.chevron.right",
              title: "Developer Mode for local sites", detail: "Show the full address and tools on local pages such as localhost and .test",
              more: "The bar lets you open your chosen inspector, reload once without the cache or skip the cache on every reload until you quit. Use the site controls or View › Developer Mode to turn it on or off for any site. Eden remembers that choice.",
              keys: [DevMode.localKey, DevMode.sitesKey],
              words: ["dev mode", "127.0.0.1", "dev server", "full url", "disable cache", "hard reload", "devtools"]),
        .init(id: "devtools", group: "developer", icon: "hammer",
              title: "Developer Tools", detail: "Choose your inspector here. Open tools in View › Developer.",
              more: "Developer Tools Full is the default. Private tabs always use Web Inspector. Removing a package clears its settings.",
              keys: ["devtools.installed", "devtools.primary", "devtools.inspectWithFull"],
              words: ["devtools", "lite", "full", "web inspector", "inspect", "console", "elements", "network",
                      "sources", "debugger", "lighthouse", "recorder", "device toolbar", "performance", "memory"]),
        .init(id: "bench", group: "developer", icon: "terminal",
              title: "Let a script drive Eden", detail: "A local socket for testing; its tabs never take over",
              more: "Its tabs open beside yours with a flask on them. See ./bench.",
              keys: ["bench"], words: ["automation", "script", "developer"]),

        // Moved to a menu, or always on: only the find field says so.
        .init(id: "autocorrect", group: "pages", icon: "textformat.abc.dottedunderline",
              title: "Correct spelling as you type", detail: "Now in Edit › Spelling and Grammar, as in Safari",
              keys: ["autocorrect"], words: ["autocorrect", "spelling", "spell"], findOnly: true),
        .init(id: "note.split", group: "window", icon: "rectangle.split.2x1",
              title: "Split View", detail: "Always there: ⌥-click a tab, drag a tab onto a page, or press ⌥⌘N",
              keys: ["splitView"], words: ["split", "side by side"], kind: .note, findOnly: true),
        .init(id: "note.groups", group: "newtabs", icon: "folder",
              title: "Tab groups", detail: "Always there: right-click a tab › Add to New Group",
              keys: ["tabs.groups"], words: ["groups", "folders"], kind: .note, findOnly: true),
        .init(id: "note.panel", group: "links", icon: "sidebar.right",
              title: "Websites in the side panel", detail: "Always there: View › Side Panel, or right-click a tab",
              keys: ["panel.sites"], words: ["side panel", "claude", "chatgpt"], kind: .note, findOnly: true),
        .init(id: "note.translate", group: "pages", icon: "translate",
              title: "Translate pages on this Mac", detail: "Always there: right-click a page › Translate Page",
              keys: ["translate.pages"], words: ["translate", "language"], kind: .note, findOnly: true),
        .init(id: "note.awake", group: "memory", icon: "sun.max",
              title: "Keep selected sites awake", detail: "Always there: Keep This Site Awake, on the site's card",
              keys: ["tabs.keepAwake"], words: ["awake", "sleep"], kind: .note, findOnly: true),
        .init(id: "note.sitesearch", group: "search", icon: "arrow.right.to.line.compact",
              title: "Search a site from the address field", detail: "Always there: type red, then Tab, and search Reddit",
              keys: ["search.sites"], words: ["tab to search", "site search"], kind: .note, findOnly: true),
        .init(id: "note.spaceGradient", group: "spaces", icon: "paintpalette",
              title: "Space colour and gradient", detail: "With Spaces on, click the space icon at the foot of the sidebar and choose Colour…",
              keys: ["spaces.gradient"], words: ["gradient", "theme", "colour", "color", "tint", "grain"], kind: .note, findOnly: true),
        .init(id: "note.sharedpins", group: "pins", icon: "pin",
              title: "Pins in every space", detail: "Always there with Spaces: right-click a pin › Keep in Every Space",
              keys: ["pins.shared"], words: ["favorites", "shared pins"], kind: .note, findOnly: true),
        .init(id: "note.pinback", group: "pins", icon: "arrow.uturn.backward",
              title: "A pin's number again goes back", detail: "Always there: press a pin's ⌘ number again to go back",
              keys: ["pins.numberBack"], words: ["cmd 1", "toggle"], kind: .note, findOnly: true),
        .init(id: "note.switcher", group: "mouse", icon: "rectangle.stack",
              title: "Keys in the tab switcher", detail: "Always there: ⌃W, ⌃R, ⌃M and ⌃O while ⌃Tab is up",
              keys: ["switcher.keys"], words: ["ctrl tab", "switcher"], kind: .note, findOnly: true),
        .init(id: "note.links", group: "links", icon: "link",
              title: "Show where links go", detail: "Always there: a link's address at the bottom of the page",
              keys: ["links.show"], words: ["status bar", "hover"], kind: .note, findOnly: true),
        .init(id: "note.flick", group: "video", icon: "hand.raised.fingers.spread",
              title: "Flick the floating video to a corner", detail: "Always there: two fingers send it to the corner they point at",
              keys: ["float.flicks"], words: ["flick", "corner"], kind: .note, findOnly: true),
    ] as [SettingsItem]).filter(offered)

    /// Rows for a feature this Mac's WebKit doesn't have aren't listed at
    /// all, on the page or in the find field (see Privacy.swift).
    private static func offered(_ item: SettingsItem) -> Bool {
        switch item.id {
        case "privacy.clickIDs": return ClickIDs.possible
        case "privacy.gpc": return PrivacySignal.possible
        // No feed of Eden's own yet (Brand.updatesEnabled).
        case "updates.version", "updates.auto": return Brand.updatesEnabled
        default: return true
        }
    }

    static func item(_ id: String) -> SettingsItem? { items.first { $0.id == id } }

    // MARK: - finding

    /// The rows whose words match what was typed, in the order of the
    /// sections. Every word typed has to be found somewhere in the row.
    static func find(_ typed: String) -> [SettingsItem] {
        let words = typed.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let order = SettingsPanel.Page.allCases
        return items
            .filter { item in
                let group = SettingsIndex.group(item.group)
                let fields = [item.title, item.detail, item.more ?? "", group?.title ?? "", item.page.title]
                    + item.words + item.keys
                return SettingsPage.matches(words, in: fields)
            }
            .sorted { (order.firstIndex(of: $0.page) ?? 0, groupOrder($0.group)) < (order.firstIndex(of: $1.page) ?? 0, groupOrder($1.group)) }
    }

    private static func groupOrder(_ id: String) -> Int { groups.firstIndex { $0.id == id } ?? 0 }

    /// Whether a dependent row means anything as things are set now. Its
    /// section hides it otherwise; the find field shows it dimmed.
    @MainActor static func applies(_ item: SettingsItem, _ prefs: Preferences) -> Bool {
        switch item.id {
        case "window.glass.pages": return prefs.glass
        case "window.glass.style": return prefs.glass && GlassStyle.liquidAvailable
        case "window.glass.clear", "window.glass.grain": return prefs.glass && !prefs.usesSpaces
        case "address.paneToolbars", "split.controls": return prefs.splitView
        case "privacy.appSites": return !prefs.appSites.isEmpty
        case "mail.default": return prefs.webmail != .none
        // Shown while on whatever the look, so it can always be turned off.
        case "pages.dusk": return prefs.look != .light || prefs.darkensPages
        case SpotifyPlayer.settingKey: return prefs.showsPlayer
        case SpotifyRowStyle.key: return prefs.spotifyEnabled
        case "inspector.dark": return prefs.look != .dark
        case "passwords.apple.save":
            if #available(macOS 15.4, *) { return prefs.applePasswords }
            return false
        case "profiles.oneWindow": return Profiles.shared.several
        case "spaces.links": return prefs.usesSpaces
        case "tabs.frontBeside": return prefs.newTabPlace == .next
        case "downloads.twice": return !prefs.asksWhereToSave
        case "launcher.key": return prefs.launcher
        default: return true
        }
    }

    /// What a dimmed dependent row says instead of its own line.
    @MainActor static func needs(_ item: SettingsItem, _ prefs: Preferences? = nil) -> String {
        switch item.id {
        case "window.glass.style" where !GlassStyle.liquidAvailable: return "Liquid Glass needs macOS 26"
        case "window.glass.clear", "window.glass.grain":
            if prefs?.glass == true { return "With Spaces on, in the space’s menu › Colour…" }
            return "Only with Glass on, in Appearance › Window"
        case "window.glass.pages", "window.glass.style": return "Only with Glass on, in Appearance › Window"
        case "address.paneToolbars", "split.controls": return "Only with Split View on"
        case "privacy.appSites": return "No saved choices"
        case "mail.default": return "Choose a webmail service first"
        case "pages.dusk": return "Only while Eden isn't set to Light"
        case SpotifyPlayer.settingKey: return "Turn on What’s playing in other tabs"
        case SpotifyRowStyle.key: return "Turn on Spotify in the sidebar"
        case "inspector.dark": return "Only while Eden isn't set to Dark"
        case "passwords.apple.save": return "Requires Apple Passwords on macOS 15.4 or later"
        case "profiles.oneWindow": return "Only with more than one profile"
        case "spaces.links": return "Only with Spaces on"
        case "tabs.frontBeside": return "Only with New tab position on After current"
        case "downloads.twice": return "Turn off Ask where to save to use this warning"
        case "launcher.key": return "Only with the address field from any app on"
        default: return ""
        }
    }
}

// MARK: - merged controls

/// Sleep tabs: Never, or how soon. `tabs.sleep` and `tabs.sleep.pace`.
enum SleepChoice: String, CaseIterable, Identifiable {
    case never, later, normal, sooner
    var id: String { rawValue }
    var title: String { self == .never ? "Never" : pace!.title }
    var pace: SleepPace? { SleepPace(rawValue: rawValue) }
    var detail: String {
        guard let pace else { return "Every tab keeps its page, however long you leave it." }
        return pace.detail.replacingOccurrences(of: ".", with: "") + ", a tab rests and wakes when you go back to it."
    }
}

/// Float the video on its own: `float.leave` and `float.away`.
enum FloatOwn: String, CaseIterable, Identifiable {
    case never, tabs, tabsOrApps
    var id: String { rawValue }
    var title: String {
        switch self {
        case .never: return "Never"
        case .tabs: return "Switching tabs"
        case .tabsOrApps: return "Tabs or apps"
        }
    }
}

/// Peek at a link: Off, or the click that does it. `links.peek` and
/// `links.peekClick`.
enum PeekChoice: String, CaseIterable, Identifiable {
    case off, shift, optionShift, optionCommand, middle
    var id: String { rawValue }
    var title: String { click?.title ?? "Off" }
    var click: PeekClick? { PeekClick(rawValue: rawValue) }
}

extension Preferences {
    var sleepChoice: SleepChoice {
        get { sleepsTabs ? (SleepChoice(rawValue: sleepPace.rawValue) ?? .normal) : .never }
        set {
            if let pace = newValue.pace { sleepPace = pace; sleepsTabs = true } else { sleepsTabs = false }
        }
    }

    /// Away alone (never seen from the switches, but possible) reads as the
    /// nearest choice that includes it.
    var floatOwn: FloatOwn {
        get { floatsAway ? .tabsOrApps : (floatsOnLeave ? .tabs : .never) }
        set {
            floatsOnLeave = newValue != .never
            floatsAway = newValue == .tabsOrApps
        }
    }

    var peekChoice: PeekChoice {
        get { peeksLinks ? (PeekChoice(rawValue: peekClick.rawValue) ?? .shift) : .off }
        set {
            if let click = newValue.click { peekClick = click; peeksLinks = true } else { peeksLinks = false }
        }
    }

    /// Set Up Like Arc: what it turns on, and what was there before, so
    /// Undo can put it back.
    struct ArcSetup {
        var side: SidebarPosition
        var spaces: Bool
    }

    var arcSnapshot: ArcSetup {
        ArcSetup(side: sidePosition, spaces: usesSpaces)
    }

    var looksLikeArc: Bool {
        sidePosition == .left && usesSpaces
    }

    /// Turns Arc's way on and says what changed.
    @discardableResult
    func setUpLikeArc() -> [String] {
        var changed: [String] = []
        if sidePosition != .left { sidePosition = .left; changed.append("tabs on the left") }
        if !usesSpaces { usesSpaces = true; changed.append("Spaces") }
        return changed
    }

    func restore(_ before: ArcSetup) {
        sidePosition = before.side
        usesSpaces = before.spaces
    }
}

// MARK: - for the bench

extension SettingsIndex {
    /// The merged controls as Settings shows them, and the switches whose
    /// defaults changed: what Tests/settings_layout.py reads back.
    @MainActor static func values(_ prefs: Preferences) -> [String: Any] {
        [
            "sidebar.position": prefs.sidePosition.rawValue,
            "address.paneToolbars": prefs.paneToolbars, "split.controls": prefs.splitControls,
            "tabs.sleep": prefs.sleepChoice.rawValue,
            "tabs.pullRequestStatus": prefs.showsPullRequestStatus,
            "float.own": prefs.floatOwn.rawValue,
            "links.peek": prefs.peekChoice.rawValue,
            "pins.linksNewTab": prefs.pinLinksOpenTabs,
            "pages.120": prefs.fastPages.rawValue,
            "swipe.history": prefs.holdsHistory,
            "links.show": prefs.showsLinks,
            "float.flicks": prefs.floatFlicks,
            "arc": prefs.looksLikeArc,
            "profiles.oneWindow": prefs.profilesInOneWindow,
            "always": [
                "splitView": prefs.splitView, "tabs.groups": prefs.usesTabGroups,
                "panel.sites": prefs.sitesInPanel, "translate": PageTranslator.enabled,
                "tabs.keepAwake": prefs.keepsSitesAwake, "search.sites": prefs.searchesSites,
                "pins.shared": prefs.sharesPins, "pins.numberBack": prefs.pinNumberGoesBack,
                "switcher.keys": prefs.switcherKeys,
            ],
        ]
    }

    /// A merged control moved as Settings moves it. False for an id or a
    /// value it doesn't know.
    @MainActor static func apply(_ id: String, _ value: Any, to prefs: Preferences) -> Bool {
        switch id {
        case "split.controls":
            guard let on = value as? Bool else { return false }
            prefs.splitControls = on
        case "address.paneToolbars":
            guard let on = value as? Bool else { return false }
            prefs.paneToolbars = on
        case "sidebar.position":
            guard let side = (value as? String).flatMap(SidebarPosition.init) else { return false }
            prefs.sidePosition = side
        case "tabs.pullRequestStatus":
            guard let on = value as? Bool else { return false }
            prefs.showsPullRequestStatus = on
        case "tabs.sleep":
            guard let choice = (value as? String).flatMap(SleepChoice.init) else { return false }
            prefs.sleepChoice = choice
        case "float.own":
            guard let choice = (value as? String).flatMap(FloatOwn.init) else { return false }
            prefs.floatOwn = choice
        case "profiles.oneWindow":
            guard let on = value as? Bool else { return false }
            prefs.profilesInOneWindow = on
        case "links.peek":
            guard let choice = (value as? String).flatMap(PeekChoice.init) else { return false }
            prefs.peekChoice = choice
        case "pins.linksNewTab":
            guard let on = value as? Bool else { return false }
            prefs.pinLinksOpenTabs = on
        case "arc.setup":
            prefs.setUpLikeArc()
        default:
            return false
        }
        return true
    }

    static func describe(_ item: SettingsItem) -> [String: Any] {
        ["id": item.id, "page": item.page.rawValue, "group": item.group,
         "groupTitle": group(item.group)?.title ?? "", "title": item.title, "detail": item.detail,
         "keys": item.keys, "findOnly": item.findOnly, "note": item.kind == .note,
         "parent": item.parent ?? ""]
    }
}
