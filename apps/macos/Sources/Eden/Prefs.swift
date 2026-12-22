import EdenCore
import Security
import SwiftUI
import WebKit

// Everything there is to set, in one observable place.
//
// Each of these is a line in the settings file and nothing more; the object
// exists so that a panel can bind to them and the rest of the window can
// redraw when one changes. Defaults are chosen so that a browser nobody has
// configured behaves the way it always did.

/// What a tab wears beside its title, and what a pinned one is reduced to: a
/// letter, or the site's own icon.
enum Glyph: String, CaseIterable, Identifiable {
    case letters, icons

    var id: String { rawValue }

    var title: String {
        switch self {
        case .letters: return "Letters"
        case .icons: return "Site icons"
        }
    }
}

enum SpotifyRowStyle: String, CaseIterable, Identifiable {
    case thin, artwork

    nonisolated static let key = "sidebar.spotify.style"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thin: return "Thin"
        case .artwork: return "Album art"
        }
    }
}

/// MiddleRelay handles the middle button. Only the other choices match
/// a link navigation by its modifiers.
enum PeekClick: String, CaseIterable {
    case shift, optionShift, optionCommand, middle

    var modified: Bool { self != .middle }

    var title: String {
        switch self {
        case .shift: return "Shift-click"
        case .optionShift: return "Option-Shift-click"
        case .optionCommand: return "Option-Command-click"
        case .middle: return "Middle-click"
        }
    }

    var flags: NSEvent.ModifierFlags {
        switch self {
        case .shift: return .shift
        case .optionShift: return [.option, .shift]
        case .optionCommand: return [.option, .command]
        case .middle: return []
        }
    }
}

/// How long a tab you aren't keeping stays open once you leave it (see
/// Closing.swift): never, or one of Arc's four choices, counted in hours.
enum TabLife: Int, CaseIterable, Identifiable {
    case never = 0, halfDay = 12, day = 24, week = 168, month = 720

    var id: Int { rawValue }
    /// Nil when tabs never close.
    var interval: TimeInterval? { self == .never ? nil : TimeInterval(rawValue) * 60 * 60 }

    var title: String {
        switch self {
        case .never: return "Never"
        case .halfDay: return "After 12 hours"
        case .day: return "After a day"
        case .week: return "After a week"
        case .month: return "After a month"
        }
    }
}

/// Where a new tab goes in the row (Settings › Tabs).
enum NewTabPlace: String {
    case next, top, end
}

/// Where Downloads opens: a tab of its own, as it always has; the side
/// panel's card floating by the downloads button; or the side panel,
/// beside the page.
enum DownloadsOpening: String, CaseIterable, Identifiable {
    case tab, popover, panel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tab: return "In a tab"
        case .popover: return "Floating by the button"
        case .panel: return "In the side panel"
        }
    }
}

/// Which edge of the window the column of tabs sits on.
enum SidebarPosition: String, CaseIterable, Identifiable {
    case left, right

    var id: String { rawValue }

    var title: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        }
    }
}

@MainActor
final class Preferences: ObservableObject {
    private let store = Store.settings

    /// Show the tools on local sites unless the site has its own choice.
    @Published var developerLocal: Bool {
        didSet { store.set(developerLocal, forKey: DevMode.localKey) }
    }

    /// A local socket a script can drive the browser through, in tabs of its
    /// own. Off unless asked for — in Settings, which is also what leaves
    /// the mark it needs at launch (see Bench.Consent).
    @Published var bench: Bool {
        didSet {
            store.set(bench, forKey: "bench")
            bench ? Bench.Consent.grant() : Bench.Consent.revoke()
        }
    }
    /// The setting said on at launch with no mark from the switch behind it,
    /// and was put back to off.
    private(set) var benchRefused = false
    /// Light, dark, or the Mac's own.
    @Published var look: Look {
        didSet {
            store.set(look.rawValue, forKey: "look")
            look.apply()
        }
    }
    /// The side panel's width, as you last left it (see SidePanel.swift).
    @Published var sidePanelWidth: CGFloat {
        didSet {
            let kept = min(max(sidePanelWidth, Preferences.sidePanelWidths.lowerBound), Preferences.sidePanelWidths.upperBound)
            if kept != sidePanelWidth { sidePanelWidth = kept; return }
            store.set(Double(sidePanelWidth), forKey: "sidepanel.width")
        }
    }
    /// Which side of the window the column is on: the left unless asked
    /// otherwise.
    @Published var sidePosition: SidebarPosition {
        didSet { store.set(sidePosition.rawValue, forKey: "sidebar.position") }
    }
    /// The column folded away whenever the pointer isn't at its edge,
    /// rather than only after ⌘S (see Fold.swift). Off unless asked for.
    @Published var sideHides: Bool {
        didSet { store.set(sideHides, forKey: "sidebar.hides") }
    }
    /// Taller lines and larger titles in the column, for anyone who finds
    /// smaller ones hard to read (#570). On unless turned off, as Eden comes (23 Nov 2026).
    @Published var roomyTabs: Bool {
        didSet { store.set(roomyTabs, forKey: "sidebar.roomy") }
    }
    /// The column's width as drawn: as its edge was last pulled.
    var columnWidth: CGFloat { sideWidth }
    /// A tab playing sound out of sight shows at the foot of the sidebar,
    /// with its pause (see Player.swift). On unless turned off, as Eden comes (23 Nov 2026).
    @Published var showsPlayer: Bool {
        didSet {
            store.set(showsPlayer, forKey: "sidebar.player")
            SpotifyPlayer.shared.setEnabled(spotifyEnabled)
        }
    }
    /// The desktop player uses the same space as the tab player. When that
    /// space is off, stop asking Spotify for the song too.
    var spotifyEnabled: Bool { showsPlayer && showsSpotifyPlayer }

    @Published var showsSpotifyPlayer: Bool {
        didSet {
            store.set(showsSpotifyPlayer, forKey: SpotifyPlayer.settingKey)
            SpotifyPlayer.shared.setEnabled(spotifyEnabled)
        }
    }
    @Published var spotifyRowStyle: SpotifyRowStyle {
        didSet { store.set(spotifyRowStyle.rawValue, forKey: SpotifyRowStyle.key) }
    }
    /// One tab's line in the column, its site's icon, and the size its
    /// title is set in.
    var sideRow: CGFloat { roomyTabs ? 36 : 28 }
    var sideMark: CGFloat { roomyTabs ? 17 : 15 }
    var sideTitle: CGFloat { roomyTabs ? 14 : 12.5 }
    /// A pinned square at its tallest: roomier too, as Dia's are.
    var pinSquare: CGFloat { roomyTabs ? 42 : 34 }
    /// How wide the column is. Pulled by its edge, and remembered.
    @Published var sideWidth: CGFloat {
        didSet { store.set(Double(sideWidth), forKey: "sidebar.width") }
    }
    /// With the tabs down the side, the page as a card: a little room
    /// around it and rounded corners (see CardEdge). On unless turned off,
    /// since 1.0.5 shipped with it; off, the page reaches the window's edges
    /// and the column is white with its hairline, as before 1.0.5 (#607).
    @Published var cards: Bool {
        didSet { store.set(cards, forKey: "layout.cards") }
    }
    /// The sidebar and frame share one pane. Pages opt in separately.
    @Published var glass: Bool {
        didSet { store.set(glass, forKey: "window.glass") }
    }
    @Published var glassPages: Bool {
        didSet { store.set(glassPages, forKey: "window.glass.pages") }
    }
    @Published var glassGrain: Double {
        didSet { store.set(glassGrain, forKey: "window.glass.grain") }
    }
    @Published var glassClear: Double {
        didSet { store.set(glassClear, forKey: "window.glass.clear") }
    }
    /// Frosted, the Mac's blur since Big Sur, or Liquid Glass, from macOS 26.
    @Published var glassStyle: GlassStyle {
        didSet { store.set(glassStyle.rawValue, forKey: "window.glass.style") }
    }
    @Published var glyph: Glyph {
        didSet { store.set(glyph.rawValue, forKey: "glyph") }
    }
    @Published var engine: Engine {
        didSet { store.set(engine.rawValue, forKey: "search.engine") }
    }
    @Published var customEngine: String {
        didSet { store.set(customEngine, forKey: "search.custom") }
    }
    /// Where Shift-Return in the address field sends the words instead of
    /// the default engine (#848). Nil, as for anyone who never picks one:
    /// Shift-Return is Return, as it always was.
    @Published var shiftEngine: Engine? {
        didSet {
            if let shiftEngine { store.set(shiftEngine.rawValue, forKey: "search.shift") }
            else { store.removeObject(forKey: "search.shift") }
        }
    }
    @Published var shiftCustom: String {
        didSet { store.set(shiftCustom, forKey: "search.shiftCustom") }
    }
    /// Shortcuts to a site's own search, ahead of the default engine (see
    /// Keyword.swift). Empty until someone adds one.
    @Published var keywords: [Keyword] {
        didSet { store.set((try? JSONEncoder().encode(keywords)) ?? Data(), forKey: "search.keywords") }
    }
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var keepsSitesAwake = true
    /// A tab gives a little under the pointer while it is pressed, as Arc's
    /// do (see Give). On unless turned off, as Eden comes (23 Nov 2026).
    @Published var tabsGive: Bool {
        didSet { store.set(tabsGive, forKey: "tabs.give") }
    }
    @Published var awakeSites: Set<String> {
        didSet { store.set(Array(awakeSites).sorted(), forKey: "tabs.awakeSites") }
    }
    /// Sized website pop-ups may use small windows instead of tabs (#552).
    /// On unless turned off, as Eden comes (23 Nov 2026).
    @Published var popupWindows: Bool {
        didSet { store.set(popupWindows, forKey: "tabs.popupWindows") }
    }
    /// Sites whose pages may open windows without a click just before
    /// (BlockedPopups.swift), each a registrable domain. Empty until you
    /// choose Always Allow on one; Settings › Privacy lists them.
    @Published var popupSites: Set<String> {
        didSet { store.set(Array(popupSites).sorted(), forKey: "privacy.popupSites") }
    }
    @Published var showsTabMemory: Bool {
        didSet { store.set(showsTabMemory, forKey: "tabs.memory") }
    }
    @Published var findCenters: Bool {
        didSet { store.set(findCenters, forKey: "find.center") }
    }
    /// Only the site and the app's bundle ID stay on this Mac.
    @Published var appSites: [String: Set<String>] {
        didSet { store.set(appSites.mapValues { $0.sorted() }, forKey: "privacy.appSites") }
    }
    /// Choosing a webmail doesn't change the Mac's default email reader.
    @Published var webmail: Webmail {
        didSet { store.set(webmail.rawValue, forKey: "mail.webmail") }
    }
    /// Tabs nobody has looked at for half an hour give their page back and
    /// keep where they were. On unless turned off.
    @Published var sleepsTabs: Bool {
        didSet { store.set(sleepsTabs, forKey: "tabs.sleep") }
    }
    /// Tabs you haven't pinned, named or grouped close once left alone this
    /// long, as in Arc. Never unless asked for.
    @Published var tabLife: TabLife {
        didSet { store.set(tabLife.rawValue, forKey: "tabs.close.after") }
    }
    /// How soon they do (see SleepPace). Normal unless chosen.
    @Published var sleepPace: SleepPace {
        didSet { store.set(sleepPace.rawValue, forKey: SleepPace.key) }
    }
    /// A tab opened behind the page — ⌘-click, the middle button, a batch
    /// of links from another app — waits to load until it is gone to, as a
    /// tab brought back from the last session does (see Browser.open).
    /// Off unless asked for.
    /// Settings › Privacy › Let sites ask to send notifications. On: a site
    /// asks on a card, and only what you allow ever reaches the Mac.
    @Published var siteNotifications: Bool {
        didSet { store.set(siteNotifications, forKey: "notifications.ask") }
    }
    @Published var lazyTabs: Bool {
        didSet { store.set(lazyTabs, forKey: "tabs.lazy") }
    }
    /// Closing the tab on screen goes back to the one viewed before it
    /// rather than the neighbour (see Browser.close). On unless turned off, as Eden comes (23 Nov 2026).
    @Published var closeGoesBack: Bool {
        didSet { store.set(closeGoesBack, forKey: "tabs.closeGoesBack") }
    }
    /// The page in front offered to your other devices with Handoff (see
    /// Handoff.swift). On unless turned off, as Eden comes (23 Nov 2026): the address and title of that
    /// page go to them, through Apple.
    @Published var handsOff: Bool {
        didSet { store.set(handsOff, forKey: "handoff") }
    }
    /// ⌃Tab shows a link opened behind the page right after the page, so a
    /// quick ⌃Tab goes to it; off, the tab left last keeps that place and
    /// the link comes next (see TabSwitcher.ordered). Off unless asked for.
    @Published var switcherBehindFirst: Bool {
        didSet { store.set(switcherBehindFirst, forKey: "tabs.switcherBehindFirst") }
    }
    /// The ⌃Tab switcher leaves out pinned tabs, showing only regular open
    /// tabs (see Browser.switcherRow). Off unless asked for (#1110).
    @Published var switcherLeavesOutPins: Bool {
        didSet { store.set(switcherLeavesOutPins, forKey: "tabs.switcherLeavesOutPins") }
    }
    /// Where a new tab goes in the row: at the top, under the New Tab row
    /// there, as in Dia, unless asked for otherwise.
    @Published var newTabPlace: NewTabPlace {
        didSet { store.set(newTabPlace.rawValue, forKey: "tabs.newPlace") }
    }
    /// With After current, a page a link opens in front goes right after
    /// the page it came from, as a ⌘-click's does, rather than to the end
    /// of the row (see Browser.frontLinksBeside). On unless turned off, as Eden comes (23 Nov 2026).
    @Published var frontLinksBeside: Bool {
        didSet { store.set(frontLinksBeside, forKey: "tabs.frontBeside") }
    }
    /// Each launch starts with a fresh window: the pins stay, last time's
    /// other tabs don't come back (see Session.startFresh). Off unless
    /// asked for (#406).
    @Published var startsFresh: Bool {
        didSet { store.set(startsFresh, forKey: Preferences.freshKey) }
    }
    nonisolated static let freshKey = "start.fresh"
    /// Ask before the Quit menu or ⌘Q closes the app. On unless turned off, as Eden comes (23 Nov 2026).
    @Published var confirmsQuit: Bool {
        didSet { store.set(confirmsQuit, forKey: Preferences.confirmQuitKey) }
    }
    nonisolated static let confirmQuitKey = "quit.confirm"
    /// Search a site from the address field: the start of its name, then
    /// Tab (see SiteSearch.swift).
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var searchesSites = true
    /// Suggestions from the search engine under the address field, as you
    /// type (see EngineSuggest.swift). On unless turned off, as Eden comes (23 Nov 2026): what is typed
    /// is sent to the engine while it is typed.
    @Published var engineSuggests: Bool {
        didSet { store.set(engineSuggests, forKey: EngineSuggest.preferenceKey) }
    }
    /// Numbers beside tabs while Command is held. Off unless asked for.
    @Published var showsTabShortcuts: Bool {
        didSet { store.set(showsTabShortcuts, forKey: "tabs.shortcuts") }
    }
    /// Read the pull request header on an open page only when asked.
    @Published var showsPullRequestStatus: Bool {
        didSet { store.set(showsPullRequestStatus, forKey: "tabs.pullRequestStatus") }
    }
    @Published var showsReading: Bool {
        didSet { store.set(showsReading, forKey: "tabs.reading") }
    }
    /// The ad blocker. On unless turned off; there is nothing else to it.
    @Published var shielded: Bool {
        didSet { store.set(shielded, forKey: "shield") }
    }
    /// Settings › Privacy › Prevent cross-site tracking, turned off: WebKit's
    /// tracking prevention off, as Safari's same switch does (see
    /// Store.keepsSignIns). On unless turned off.
    @Published var keepsSignIns: Bool {
        didSet {
            store.set(keepsSignIns, forKey: "sites.keep")
            Store.keepsSignIns = keepsSignIns
        }
    }
    /// Global Privacy Control sent with every request (see Privacy.swift).
    /// On unless turned off.
    @Published var sendsPrivacySignal: Bool {
        didSet {
            store.set(sendsPrivacySignal, forKey: "privacy.gpc")
            PrivacySignal.on = sendsPrivacySignal
        }
    }
    /// A choice made in Eden on this Mac. Store carries older defaults
    /// over on first launch, so give this consent its own key.
    nonisolated static let captivePortalKey = "eden.network.captivePortal"
    @Published var detectsCaptivePortals: Bool {
        didSet {
            store.set(detectsCaptivePortals, forKey: Self.captivePortalKey)
            CaptivePortal.shared.setEnabled(detectsCaptivePortals)
        }
    }
    /// Ad-click IDs taken off links before the page loads (see
    /// Privacy.swift). On unless turned off.
    @Published var removesClickIDs: Bool {
        didSet {
            store.set(removesClickIDs, forKey: "privacy.clickIDs")
            ClickIDs.on = removesClickIDs
        }
    }
    /// Whether sites may ask for a passkey here. Off sends them to the
    /// password instead — the only thing that works in a build without
    /// Apple's browser entitlement.
    @Published var passkeys: Bool {
        didSet { store.set(passkeys, forKey: "passkeys") }
    }
    /// Whether this build can actually do them: signed with the entitlement,
    /// its profile embedded. Fixed for the life of the process.
    let passkeysPossible: Bool

    /// Asked of the running process's own signature, which is the only thing
    /// that decides it — a profile file in the bundle proves nothing on its
    /// own, and an ad-hoc build has neither.
    static var entitledToPasskeys: Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(
            task, "com.apple.developer.web-browser.public-key-credential" as CFString, nil
        )
        return (value as? Bool) == true
    }
    @Published var downloads: URL {
        didSet { store.set(downloads.path, forKey: "downloads") }
    }
    @Published var asksWhereToSave: Bool {
        didSet { store.set(asksWhereToSave, forKey: "downloads.ask") }
    }
    /// Ask before downloading a file again: one still coming
    /// in is shown in Downloads instead, one already here is asked about.
    @Published var warnsDownloadingTwice: Bool {
        didSet { store.set(warnsDownloadingTwice, forKey: "downloads.twice") }
    }
    /// Offer to keep a password the first time a site sees it.
    @Published var savesPasswords: Bool {
        didSet { store.set(savesPasswords, forKey: "passwords.save") }
    }
    /// macOS supplies a suggestion at the code field. Eden never reads Messages.
    @Published var offersMessageCodes: Bool {
        didSet { store.set(offersMessageCodes, forKey: "passwords.messages") }
    }
    /// Put a kept name and password into a sign-in as soon as one appears.
    @Published var fillsPasswords: Bool {
        didSet { store.set(fillsPasswords, forKey: "passwords.fill") }
    }
    /// Your card in Contacts under the boxes for your name, email, phone and
    /// address (MeCard). Off unless turned on, which is when macOS asks.
    @Published var fillsContacts: Bool {
        didSet {
            store.set(fillsContacts, forKey: "contacts.fill")
            FormRelay.contacts = fillsContacts
        }
    }
    @Published var savesToApplePasswords: Bool {
        didSet { store.set(savesToApplePasswords, forKey: "passwords.apple.save") }
    }
    /// Accounts from the Mac's Passwords app under the sign-in box too, by
    /// Apple's helper for its Chrome extension (ApplePasswords.swift). Off
    /// unless turned on: unofficial, and it pairs with a code.
    @Published var applePasswords: Bool {
        didSet { store.set(applePasswords, forKey: "passwords.apple") }
    }
    /// The first launch has been walked through. Until then the welcome
    /// stands over the window.
    @Published var welcomed: Bool {
        didSet { store.set(welcomed, forKey: "welcomed") }
    }
    /// macOS's own autocorrect, inside web pages: the little "Not ×" that
    /// capitalises what you meant to leave lower-case. As the Mac has it
    /// (System Settings › Keyboard › Correct spelling automatically) until
    /// the switch here is used.
    @Published var autocorrect: Bool {
        didSet {
            store.set(autocorrect, forKey: "autocorrect")
            // Every page, open and to come: WebKit's one switch for them all.
            Preferences.switchWebKit(autocorrect: autocorrect)
        }
    }
    /// How big every site is drawn until it has been zoomed on its own.
    @Published var pageZoom: Double {
        didSet { store.set(pageZoom, forKey: "pageZoom") }
    }
    /// The stops the setting steps through — every 5%, from as small as
    /// anyone reads to as big as a page is worth.
    static let zooms: [Double] = stride(from: 50, through: 300, by: 5).map { Double($0) / 100 }

    /// Pages with no dark look of their own darkened while the frame is
    /// dark (see Dusk.swift). Off unless asked for.
    @Published var darkensPages: Bool {
        didSet {
            store.set(darkensPages, forKey: "pages.dusk")
            Dusk.shared.on = darkensPages
        }
    }

    /// View › Edit Site Style… (SiteStyles.swift). Turning it off keeps the CSS.
    @Published var sitesStyles: Bool {
        didSet {
            store.set(sitesStyles, forKey: "sites.styles")
            SiteStyles.shared.on = sitesStyles
        }
    }

    /// Capture… in the View menu (see Snap.swift). Off unless asked for.
    @Published var capturesPages: Bool {
        didSet { store.set(capturesPages, forKey: "pages.capture") }
    }

    /// Chrome's colors on the Web Inspector (see Inspector.swift). On unless turned off, as Eden comes (23 Nov 2026).
    @Published var inspectorChrome: Bool {
        didSet {
            store.set(inspectorChrome, forKey: "inspector.chrome")
            guard inspectorChrome != oldValue else { return }
            Browser.coatOpenInspectors()
        }
    }

    /// The Web Inspector stays dark while Eden is light. Off, it follows
    /// Appearance. Off unless asked for.
    @Published var inspectorDark: Bool {
        didSet {
            store.set(inspectorDark, forKey: "inspector.dark")
            guard inspectorDark != oldValue else { return }
            Browser.coatOpenInspectors()
        }
    }

    /// A click of the wheel scrolls the page as on Windows (see AutoScroll.swift).
    /// Off unless asked for.
    @Published var autoScroll: Bool {
        didSet {
            store.set(autoScroll, forKey: "autoscroll")
            AutoScroll.on = autoScroll
        }
    }
    /// Pages draw at 120 frames a second on a screen that can (see FrameRate.swift).
    /// On power unless chosen otherwise.
    @Published var fastPages: FastPages {
        didSet {
            store.set(fastPages.rawValue, forKey: "pages.120.mode")
            FrameRate.mode = fastPages
        }
    }
    /// Follow a new file from the click into Downloads (DownloadFlight.swift).
    @Published var animatesDownloads: Bool {
        didSet { store.set(animatesDownloads, forKey: DownloadFlight.settingKey) }
    }
    /// Springs become a short ease-out in Low Power Mode (see Motion.light),
    /// and idle tabs sleep after Sooner's ten minutes at most (see
    /// Motion.savingPower). On unless turned off, as Eden comes (23 Nov 2026), and nothing changes until
    /// the Mac is asked to save power.
    @Published var lightMotion: Bool {
        didSet { store.set(lightMotion, forKey: Motion.lightKey) }
    }
    /// Every transition immediate, whatever the Mac's Reduce Motion says
    /// (see Motion.instant). Off unless turned on.
    @Published var instantMotion: Bool {
        didSet {
            store.set(instantMotion, forKey: Motion.instantKey)
            Motion.instant = instantMotion
        }
    }
    /// The click chosen in Settings › Keyboard & Mouse. Shift-click by default.
    @Published var peekClick: PeekClick {
        didSet { store.set(peekClick.rawValue, forKey: "links.peekClick") }
    }
    /// Open a clicked link over the page (see Peek.swift). On unless turned off.
    @Published var peeksLinks: Bool {
        didSet { store.set(peeksLinks, forKey: "links.peek") }
    }
    /// Reading mode shows a site's own markdown copy of the page when it
    /// publishes one, and works the article out only when it doesn't (see
    /// Reader.twin). Off unless asked for.
    @Published var readsTwins: Bool {
        didSet { store.set(readsTwins, forKey: "reader.twins") }
    }
    /// Reading mode goes dark with the window, with a light/dark/window
    /// switch in its corner (see ReaderLook). On unless turned off, as Eden comes (23 Nov 2026); off,
    /// the article is always white.
    @Published var readerFollowsLook: Bool {
        didSet { store.set(readerFollowsLook, forKey: "reader.follows") }
    }
    /// A link from another app always opens in a small window of its own
    /// (see Little.swift). With this on, a link to a page already open in a
    /// tab goes to that tab instead (see Links.little). Off unless asked for.
    @Published var littleFindsTabs: Bool {
        didSet { store.set(littleFindsTabs, forKey: "links.little.tabs") }
    }
    /// Links to chosen sites open in their space (see SpaceRoutes.swift).
    /// Off unless asked for, and only with spaces on.
    @Published var sendsLinksToSpaces: Bool {
        didSet { store.set(sendsLinksToSpaces, forKey: SpaceRoutes.key) }
    }
    /// Which site goes to which space, for that.
    @Published var spaceRoutes: [SpaceRoute] {
        didSet { store.set(spaceRoutes.map(\.plist), forKey: SpaceRoutes.rulesKey) }
    }
    /// The downloads button always in the chrome, not only while something
    /// downloads (see Fetching.swift). Off unless asked for.
    @Published var alwaysShowsDownloads: Bool {
        didSet { store.set(alwaysShowsDownloads, forKey: "downloads.button") }
    }
    /// Where Downloads opens, from its button, ⇧⌘J or the menu (see
    /// Browser.showDownloads). A tab unless asked for.
    @Published var downloadsOpening: DownloadsOpening {
        didSet { store.set(downloadsOpening.rawValue, forKey: "downloads.open") }
    }
    /// Where a link goes, at the bottom of the page while the pointer is on
    /// it (see StatusLine.swift). On unless turned off.
    @Published var showsLinks: Bool {
        didSet {
            store.set(showsLinks, forKey: "links.show")
            HoveredLink.on = showsLinks
        }
    }
    /// A back or forward swipe held once armed shows the pages that way to
    /// pick from (see PageView.openList). On unless turned off.
    @Published var holdsHistory: Bool {
        didSet {
            store.set(holdsHistory, forKey: "swipe.history")
            PageView.holdsHistory = holdsHistory
        }
    }
    /// Two fingers flick the floating video to a corner (see Float.swift).
    /// On unless turned off.
    @Published var floatFlicks: Bool {
        didSet {
            store.set(floatFlicks, forKey: "float.flicks")
            Float.flicks = floatFlicks
        }
    }
    /// A button on the floating video tucks it into a corner (see Float.swift).
    /// On unless turned off, as Eden comes (23 Nov 2026).
    @Published var floatMinimizes: Bool {
        didSet {
            store.set(floatMinimizes, forKey: "float.minimize")
            Float.minimizes = floatMinimizes
        }
    }
    /// A video playing floats out when another app comes to the front, and
    /// back when Eden does (see Browser.appLeft). Off unless asked for.
    @Published var floatsAway: Bool {
        didSet { store.set(floatsAway, forKey: "float.away") }
    }
    /// Videos wait for a click instead of starting by themselves, as Safari's
    /// Never Auto-Play has it (see Web.configuration). Off unless asked for.
    @Published var waitsForPlay: Bool {
        didSet { store.set(waitsForPlay, forKey: Preferences.waitsKey) }
    }
    nonisolated static let waitsKey = "media.click"
    /// Translate Page in the page's right-click menu, on this Mac only
    /// (Translate.swift).
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var translatesPages = true
    /// Empty follows the Mac's preferred language.
    @Published var translateTarget: String {
        didSet { store.set(translateTarget, forKey: "translate.target") }
    }
    /// The languages whose pages are translated as they open, chosen from
    /// the translated sign's menu (never from a private tab). None at first.
    @Published var translateAlways: Set<String> {
        didSet { store.set(Array(translateAlways).sorted(), forKey: PageTranslator.alwaysKey) }
    }
    /// A video playing on a video site comes out into the floating window
    /// when you go to another tab (Browser.leaving). On, as it always was;
    /// the switch is for turning it off.
    @Published var floatsOnLeave: Bool {
        didSet { store.set(floatsOnLeave, forKey: "float.leave") }
    }
    /// Websites in the side panel (SidePanel.swift).
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var sitesInPanel = true
    /// The website last put in the side panel, for View › Side Panel.
    @Published var panelSite: String {
        didSet { store.set(panelSite, forKey: "panel.site") }
    }
    /// Which window a floating video goes into: macOS's picture in picture
    /// unless Eden's own is chosen, as Eden comes (23 Nov 2026; see
    /// NativePiP.swift).
    @Published var floatStyle: FloatStyle {
        didSet {
            store.set(floatStyle.rawValue, forKey: "float.style")
            NativePiP.allowEverywhere()
        }
    }
    /// Escape on a page filling the screen leaves only when pressed twice
    /// within two seconds, as in Arc; the first puts up a reminder (see
    /// FullScreenEscape). Off unless asked for: one press leaves, as in
    /// Safari.
    @Published var escapeTwice: Bool {
        didSet { store.set(escapeTwice, forKey: "fullscreen.escapeTwice") }
    }
    /// The window stays whole and in use on its own desktop while a page
    /// fills the screen on another, its other tabs in reach (see
    /// Browser.fillsHere). Off unless asked for: the window steps aside
    /// behind the video, as in Safari.
    @Published var keepsWindow: Bool {
        didSet { store.set(keepsWindow, forKey: "fullscreen.keepsWindow") }
    }
    /// A newer build is fetched, checked and put in place on its own, as it
    /// always was. Off, Eden still looks every hour and says so, and waits
    /// for Install in Settings (see Updater.installsOnItsOwn).
    @Published var installsUpdates: Bool {
        didSet {
            store.set(installsUpdates, forKey: Updater.installKey)
            // Switched back on with one waiting: it goes in now.
            if installsUpdates { Updater.shared.install() }
        }
    }
    /// Separate sets of tabs, each with its own sign-ins (see Spaces.swift).
    /// Off unless asked for.
    @Published var usesSpaces: Bool {
        didSet { store.set(usesSpaces, forKey: "spaces") }
    }
    /// Profiles in one window (see OneWindow.swift): a space of another
    /// profile, chosen, brings that profile's window into this one's place.
    /// Off unless asked for; turned off, the windows tucked away come out.
    @Published var profilesInOneWindow: Bool {
        didSet {
            store.set(profilesInOneWindow, forKey: "profiles.oneWindow")
            if oldValue, !profilesInOneWindow { Browsers.unmerge() }
        }
    }
    /// Named, collapsible sections in the sidebar.
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var usesTabGroups = true
    /// ⌘-click on a pin opens a new tab at its address (or moves a wandered
    /// pin into the loose tabs), as in Arc. Off, ⌘-click adds the pin to the
    /// tab selection.
    @Published var pinCommandOpensTab: Bool {
        didSet { store.set(pinCommandOpensTab, forKey: "pins.commandNewTab") }
    }
    /// A link clicked in a pin opens among the loose tabs, leaving the pin in place.
    @Published var pinLinksOpenTabs: Bool {
        didSet { store.set(pinLinksOpenTabs, forKey: "pins.linksNewTab") }
    }
    /// A pin's ⌘ number pressed again, on that pin, goes back to the tab
    /// you were on before it.
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var pinNumberGoesBack = true
    /// Pins every space shows above its own, as Arc's favourites sit above
    /// every space (see Pins.shared).
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var sharesPins = true
    /// Whether the shared pins are in the rows: asked for, and with Spaces
    /// on. Off, they wait in pins.json for the switch to come back.
    var showsSharedPins: Bool { sharesPins && usesSpaces }
    /// The AI add-on: summaries of the page and questions about it (see
    /// AIAssist). Off unless asked for; nothing is sent until you ask.
    @Published var ai: Bool {
        didSet {
            // Never on in a build without it (AI.shipped); a test run's
            // bench may still turn it on to exercise the code.
            if ai, !AI.shipped, !Store.testing { ai = false; return }
            store.set(ai, forKey: "ai")
        }
    }
    /// Where its answers come from. None until you choose.
    @Published var aiProvider: AIProvider? {
        didSet { store.set(aiProvider?.rawValue, forKey: "ai.provider") }
    }
    /// The model asked for at each provider, where it isn't the default.
    @Published private(set) var aiModels: [String: String] {
        didSet { store.set(aiModels, forKey: "ai.models") }
    }

    func aiModel(for provider: AIProvider) -> String {
        let chosen = (aiModels[provider.rawValue] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return chosen.isEmpty ? provider.defaultModel : chosen
    }

    /// A model's name, and nothing that isn't one: no spaces, no key pasted
    /// into the wrong field (which would go out in a request).
    func setAIModel(_ model: String, for provider: AIProvider) {
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let looksLikeKey = ["sk-", "AIza", "AQ.", "gsk_", "hf_"].contains { name.hasPrefix($0) } || name.count > 100
        guard name.isEmpty || (!looksLikeKey && name.range(of: #"^[A-Za-z0-9._:/@\-]+$"#, options: .regularExpression) != nil)
        else { return }
        aiModels[provider.rawValue] = name
    }

    /// Two pages share one place in the tab row.
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var splitView = true
    @Published var splitControls: Bool {
        didSet { store.set(splitControls, forKey: "split.controls") }
    }
    /// A row of navigation buttons and an address above each page of a split.
    @Published var paneToolbars: Bool {
        didSet { store.set(paneToolbars, forKey: "address.paneToolbars") }
    }
    /// ⌃W, ⌃R, ⌃M and ⌃O on the ⌃Tab switcher's card picked, with the keys
    /// listed under the tabs (see TabSwitcher.Action).
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var switcherKeys = true
    /// The address field from any app, as Spotlight's comes: a key of your
    /// own raises it over the app in front, and Return opens what was typed
    /// in Eden (see Launcher.swift). Off unless asked for, and no key
    /// taken from the Mac until one is chosen (#783).
    @Published var launcher: Bool {
        didSet { store.set(launcher, forKey: "launcher.on") }
    }
    /// The key it is on, chosen in Settings. None until then.
    @Published var launcherKey: LauncherKey? {
        didSet {
            if let launcherKey, let data = try? JSONEncoder().encode(launcherKey) {
                store.set(data, forKey: "launcher.key")
            } else {
                store.removeObject(forKey: "launcher.key")
            }
        }
    }

    /// Three settings that sync took new defaults on 23 Nov 2026, when Eden
    /// took on the owner's own (SettingsIndexTests). A Mac already in use
    /// writes the old ones down, once, where it never chose: each reads as
    /// it did, so sync finds nothing changed here and stamps no edit over a
    /// choice another device made (SyncMerge.stamp). A fresh install writes
    /// nothing, and starts with the new ones.
    nonisolated static let syncedBefore: [String: Any] = ["glyph": "letters", "search.suggest": false, "quit.confirm": false]
    nonisolated static let syncedBeforeKey = "defaults.syncedBefore"

    nonisolated static func keepSyncedBefore(in store: UserDefaults) {
        guard !store.bool(forKey: syncedBeforeKey) else { return }
        store.set(true, forKey: syncedBeforeKey)
        // In use before: past the welcome, or there before the welcome was.
        guard store.bool(forKey: "welcomed") || store.object(forKey: "glyph") != nil else { return }
        for (key, value) in syncedBefore where store.object(forKey: key) == nil { store.set(value, forKey: key) }
    }

    init() {
        Preferences.keepSyncedBefore(in: store)
        // Tests serve ordinary pages on loopback.
        developerLocal = store.object(forKey: DevMode.localKey) as? Bool ?? !Store.testing
        // Carried over from when there were four ways of holding the browser
        // and this was one of them.
        // The Mac's own unless asked otherwise — a Mac in dark mode expects
        // a dark browser, pages included.
        let scripted = store.bool(forKey: "bench")
        let allowed = scripted && (Store.testing || Bench.Consent.given)
        bench = allowed
        if scripted, !allowed {
            benchRefused = true
            store.set(false, forKey: "bench")
        }
        let chosen = store.string(forKey: "look").flatMap(Look.init) ?? .system
        look = chosen
        // Before the first window, and not deferred: the window that is about
        // to be made should be made in the right appearance. Through `shared`
        // rather than `NSApp`: on macOS 14 SwiftUI builds this before it has
        // made the application, and `NSApp` is still nil here.
        NSApplication.shared.appearance = chosen.appearance
        sidePanelWidth = min(max(CGFloat(store.object(forKey: "sidepanel.width") as? Double ?? 380),
                                 Preferences.sidePanelWidths.lowerBound), Preferences.sidePanelWidths.upperBound)
        splitControls = store.bool(forKey: "split.controls")
        paneToolbars = store.bool(forKey: "address.paneToolbars")
        sidePosition = store.string(forKey: "sidebar.position").flatMap(SidebarPosition.init) ?? .left
        sideHides = store.bool(forKey: "sidebar.hides")
        roomyTabs = store.object(forKey: "sidebar.roomy") as? Bool ?? true
        showsSpotifyPlayer = store.bool(forKey: SpotifyPlayer.settingKey)
        spotifyRowStyle = store.string(forKey: SpotifyRowStyle.key).flatMap(SpotifyRowStyle.init(rawValue:)) ?? .thin
        showsPlayer = store.object(forKey: "sidebar.player") as? Bool ?? true
        let width = store.object(forKey: "sidebar.width") as? Double ?? Double(Metrics.side)
        sideWidth = min(Metrics.sideMax, max(Metrics.sideMin, CGFloat(width)))
        cards = store.object(forKey: "layout.cards") as? Bool ?? true
        glass = store.bool(forKey: "window.glass")
        glassPages = store.bool(forKey: "window.glass.pages")
        glassGrain = (store.object(forKey: "window.glass.grain") as? Double).map { min(1, max(0, $0)) } ?? 0.2
        glassClear = (store.object(forKey: "window.glass.clear") as? Double).map { min(1, max(0, $0)) } ?? 0.5
        glassStyle = store.string(forKey: "window.glass.style").flatMap(GlassStyle.init) ?? .frosted
        glyph = store.string(forKey: "glyph").flatMap(Glyph.init) ?? .icons
        engine = store.string(forKey: "search.engine").flatMap(Engine.init) ?? .standard
        customEngine = store.string(forKey: "search.custom") ?? ""
        shiftEngine = store.string(forKey: "search.shift").flatMap(Engine.init)
        shiftCustom = store.string(forKey: "search.shiftCustom") ?? ""
        keywords = store.data(forKey: "search.keywords")
            .flatMap { try? JSONDecoder().decode([Keyword].self, from: $0) } ?? []
        tabsGive = store.object(forKey: "tabs.give") as? Bool ?? true
        awakeSites = Set(store.stringArray(forKey: "tabs.awakeSites") ?? [])
        popupWindows = store.object(forKey: "tabs.popupWindows") as? Bool ?? true
        popupSites = Set(store.stringArray(forKey: "privacy.popupSites") ?? [])
        showsTabMemory = store.bool(forKey: "tabs.memory")
        findCenters = store.bool(forKey: "find.center")
        appSites = (store.dictionary(forKey: "privacy.appSites") as? [String: [String]])?
            .mapValues { Set($0) }.filter { !$0.value.isEmpty } ?? [:]
        webmail = store.string(forKey: "mail.webmail").flatMap(Webmail.init(rawValue:)) ?? .none
        sleepsTabs = store.object(forKey: "tabs.sleep") as? Bool ?? true
        tabLife = TabLife(rawValue: store.integer(forKey: "tabs.close.after")) ?? .never
        sleepPace = SleepPace.chosen
        lazyTabs = store.bool(forKey: "tabs.lazy")
        closeGoesBack = store.object(forKey: "tabs.closeGoesBack") as? Bool ?? true
        handsOff = store.object(forKey: "handoff") as? Bool ?? true
        switcherBehindFirst = store.bool(forKey: "tabs.switcherBehindFirst")
        switcherLeavesOutPins = store.bool(forKey: "tabs.switcherLeavesOutPins")
        frontLinksBeside = store.object(forKey: "tabs.frontBeside") as? Bool ?? true
        newTabPlace = store.string(forKey: "tabs.newPlace").flatMap(NewTabPlace.init(rawValue:)) ?? .top
        startsFresh = store.bool(forKey: Preferences.freshKey)
        confirmsQuit = store.object(forKey: Preferences.confirmQuitKey) as? Bool ?? true
        engineSuggests = store.object(forKey: EngineSuggest.preferenceKey) as? Bool ?? EngineSuggest.enabledByDefault
        siteNotifications = store.object(forKey: "notifications.ask") as? Bool ?? true
        showsTabShortcuts = store.bool(forKey: "tabs.shortcuts")
        showsPullRequestStatus = store.bool(forKey: "tabs.pullRequestStatus")
        showsReading = store.object(forKey: "tabs.reading") as? Bool ?? true
        shielded = store.object(forKey: "shield") as? Bool ?? true
        let keeps = store.bool(forKey: "sites.keep")
        keepsSignIns = keeps
        // Before the first page is loaded into the store.
        Store.keepsSignIns = keeps
        Spaces.everyStore.forEach(Store.followCookies)
        let signals = store.object(forKey: "privacy.gpc") as? Bool ?? true
        sendsPrivacySignal = signals
        PrivacySignal.on = signals
        detectsCaptivePortals = store.bool(forKey: Self.captivePortalKey)
        let removes = store.object(forKey: "privacy.clickIDs") as? Bool ?? true
        removesClickIDs = removes
        ClickIDs.on = removes
        // Offered by default only in a build that can actually do them —
        // one with Apple's browser entitlement and its profile embedded. A
        // choice made under the other kind of build is not a choice about
        // this one: the first run of a build that can offers them, and the
        // first run of one that can't — a release swapped for a build of your
        // own — stops offering them, which would strand every sign-in on a
        // passkey path that can only fail. From then on the switch is the
        // person's. "passkeys.for" is the kind of build the switch was last
        // set under; before it there was only "passkeys.entitled", which a
        // build that couldn't wrote on its first run as well.
        let entitled = Preferences.entitledToPasskeys
        passkeysPossible = entitled
        let settledFor = store.object(forKey: "passkeys.for") as? Bool
            ?? (entitled && store.bool(forKey: "passkeys.entitled") ? true : nil)
        let offers: Bool
        if settledFor != entitled {
            offers = entitled
            store.set(entitled, forKey: "passkeys")
        } else {
            offers = store.object(forKey: "passkeys") as? Bool ?? entitled
        }
        passkeys = offers
        FormRelay.passkeysOffered = offers
        store.set(entitled, forKey: "passkeys.for")
        store.set(entitled, forKey: "passkeys.entitled")
        // A test run downloads into its own folder: ~/Downloads would have
        // macOS stop it to ask for access, with a dialog on the screen of
        // whoever is working beside it.
        let testDownloads = Store.folder.appendingPathComponent("Downloads", isDirectory: true)
        if Store.testing { try? FileManager.default.createDirectory(at: testDownloads, withIntermediateDirectories: true) }
        downloads = Store.testing
            ? testDownloads
            : (store.string(forKey: "downloads")).map { URL(fileURLWithPath: $0) }
                ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        asksWhereToSave = store.bool(forKey: "downloads.ask")
        warnsDownloadingTwice = store.object(forKey: "downloads.twice") as? Bool ?? true
        savesPasswords = store.object(forKey: "passwords.save") as? Bool ?? true
        fillsPasswords = store.object(forKey: "passwords.fill") as? Bool ?? true
        offersMessageCodes = store.object(forKey: "passwords.messages") as? Bool ?? true
        savesToApplePasswords = store.bool(forKey: "passwords.apple.save")
        applePasswords = store.bool(forKey: "passwords.apple")
        let contacts = store.bool(forKey: "contacts.fill")
        fillsContacts = contacts
        FormRelay.contacts = contacts
        // Anyone who already has a session was here before the welcome
        // existed; they are not asked to sit through it.
        welcomed = store.bool(forKey: "welcomed") || store.object(forKey: "glyph") != nil
        usesSpaces = store.bool(forKey: "spaces")
        profilesInOneWindow = store.bool(forKey: "profiles.oneWindow")
        pinCommandOpensTab = store.bool(forKey: "pins.commandNewTab")
        pinLinksOpenTabs = store.bool(forKey: "pins.linksNewTab")
        // Pinned rows, their folders and pins keeping their site are always
        // on now that pins are where pages are kept (#6): their switches are
        // gone, and so is what they kept.
        for key in ["pins.list", "pins.folders", "pins.home", "pins.peek"] { store.removeObject(forKey: key) }
        ai = AI.shipped && store.bool(forKey: "ai")
        aiProvider = store.string(forKey: "ai.provider").flatMap(AIProvider.init(rawValue:))
        aiModels = store.dictionary(forKey: "ai.models") as? [String: String] ?? [:]
        // ⌘T's field over the page is the only new tab now: the switch
        // between it and a blank tab is gone, and so is what it kept.
        store.removeObject(forKey: "newtab.floating")
        launcher = store.bool(forKey: "launcher.on")
        launcherKey = store.data(forKey: "launcher.key").flatMap { try? JSONDecoder().decode(LauncherKey.self, from: $0) }
        // The field lists the sites you go to most whenever it is empty
        // (FieldOffers.swift): the switch for a few recent places is gone.
        store.removeObject(forKey: "newtab.recent")
        // On for everyone who never touched it (24 Oct 2026).
        let history = store.object(forKey: "swipe.history") as? Bool ?? true
        holdsHistory = history
        PageView.holdsHistory = history
        // On for everyone who never touched these three switches (Drice,
        // 27 Sep 2026); a choice made before stands.
        let flicks = store.object(forKey: "float.flicks") as? Bool ?? true
        floatFlicks = flicks
        Float.flicks = flicks
        let minimizes = store.object(forKey: "float.minimize") as? Bool ?? true
        floatMinimizes = minimizes
        Float.minimizes = minimizes
        floatsAway = store.bool(forKey: "float.away")
        floatsOnLeave = store.object(forKey: "float.leave") as? Bool ?? true
        panelSite = store.string(forKey: "panel.site") ?? ""
        floatStyle = store.string(forKey: "float.style").flatMap(FloatStyle.init(rawValue:)) ?? .system
        escapeTwice = store.bool(forKey: "fullscreen.escapeTwice")
        keepsWindow = store.bool(forKey: "fullscreen.keepsWindow")
        waitsForPlay = store.bool(forKey: Preferences.waitsKey)
        translateTarget = store.string(forKey: "translate.target") ?? ""
        translateAlways = Set(store.stringArray(forKey: PageTranslator.alwaysKey) ?? [])
        installsUpdates = store.object(forKey: Updater.installKey) as? Bool ?? true
        peeksLinks = store.object(forKey: "links.peek") as? Bool ?? true
        peekClick = store.string(forKey: "links.peekClick").flatMap(PeekClick.init(rawValue:)) ?? .shift
        readsTwins = store.bool(forKey: "reader.twins")
        readerFollowsLook = store.object(forKey: "reader.follows") as? Bool ?? true
        littleFindsTabs = store.bool(forKey: "links.little.tabs")
        sendsLinksToSpaces = store.bool(forKey: SpaceRoutes.key)
        spaceRoutes = (store.array(forKey: SpaceRoutes.rulesKey) ?? []).compactMap(SpaceRoute.init(plist:))
        // Bookmarks left the Mac when pins took their place (#6): the bar's
        // switch, and which browser's bookmarks filled the top of the list
        // first, are gone with them.
        for key in ["bookmarks.bar", "bookmarks.top"] { store.removeObject(forKey: key) }
        alwaysShowsDownloads = store.bool(forKey: "downloads.button")
        downloadsOpening = store.string(forKey: "downloads.open").flatMap(DownloadsOpening.init(rawValue:)) ?? .tab
        let links = store.object(forKey: "links.show") as? Bool ?? true
        showsLinks = links
        HoveredLink.on = links
        let dusk = store.bool(forKey: "pages.dusk")
        darkensPages = dusk
        Dusk.shared.on = dusk
        let styles = store.object(forKey: "sites.styles") as? Bool ?? true
        sitesStyles = styles
        SiteStyles.shared.on = styles
        capturesPages = store.bool(forKey: "pages.capture")
        inspectorChrome = store.object(forKey: "inspector.chrome") as? Bool ?? true
        inspectorDark = store.bool(forKey: "inspector.dark")
        let scrolls = store.bool(forKey: "autoscroll")
        autoScroll = scrolls
        AutoScroll.on = scrolls
        // "pages.120" was a switch before it was three choices: on is now
        // always, an explicit off never. Never touched: On power (24 Oct
        // 2026), which changes nothing on battery.
        let fast = store.string(forKey: "pages.120.mode").flatMap(FastPages.init)
            ?? (store.object(forKey: "pages.120") as? Bool).map { $0 ? FastPages.always : .never }
            ?? .onPower
        fastPages = fast
        FrameRate.mode = fast
        animatesDownloads = store.bool(forKey: DownloadFlight.settingKey)
        lightMotion = store.object(forKey: Motion.lightKey) as? Bool ?? true
        let instant = store.bool(forKey: Motion.instantKey)
        instantMotion = instant
        Motion.instant = instant
        // Left behind by the Web Inspector's switch, from before it was
        // always there.
        store.removeObject(forKey: "inspector")
        let corrects = store.object(forKey: "autocorrect") as? Bool
            ?? NSSpellChecker.isAutomaticSpellingCorrectionEnabled
        autocorrect = corrects
        // Before the first web view exists: WebKit reads these once.
        Preferences.tellWebKit(autocorrect: corrects)
        Substitution.register()
        pageZoom = store.object(forKey: "pageZoom") as? Double ?? 1
        // Left behind by an assistant this browser no longer has.
        for key in ["mind.model", "mind.effort", "mind.acting", "mind.width", "mind.open"] {
            store.removeObject(forKey: key)
        }
        // The tabs are only ever down a side, with their titles (#27): the
        // choice of the tabs across the top, the column as icons only, ⌘S
        // making it so, and the strip's own switches are gone, and so is
        // what they kept.
        for key in ["sidebar", "manner", "sidebar.settled", "sidebar.icons", "sidebar.foldIcons",
                    "tabs.compact", "toolbar.left"] {
            store.removeObject(forKey: key)
        }
        // One behaviour for everyone (#41): ⇧⌘T reopens a tab and ⌘Z is the
        // page's, the address field always knows Eden's commands, and links
        // from other apps always open in a small window. Their switches are
        // gone, and so is what they kept.
        for key in ["tabs.undoReopens", "commandbar", "links.little"] {
            store.removeObject(forKey: key)
        }
        // A close never makes a new tab now: with nothing to go back to, the
        // window shows nothing in front (see Browser.landing). The switch
        // that left a new tab after the last one is gone, and its line too.
        store.removeObject(forKey: "tabs.newAfterLast")
        SpotifyPlayer.shared.setEnabled(spotifyEnabled)
    }

    /// The folder the settings file is in, watched for as long as the app
    /// runs (see followFile).
    private var fileWatch: DispatchSourceFileSystemObject?

    /// A line of the settings file changed from outside, by `defaults write`
    /// while Eden runs, moves its switch at once, as if it had been
    /// flipped in Settings. The folder rather than the file: `defaults` puts
    /// a new file in place of the old one. Nothing else hears it on macOS
    /// 27.2: UserDefaults.didChangeNotification only fires for this
    /// process's own writes, and KVO misses every key with a dot in it.
    /// Started once, at launch, for the app's own settings (see Links).
    func followFile() {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences")
        let handle = open(folder.path, O_EVTONLY)
        guard handle >= 0 else { return }
        let watch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle, eventMask: .write, queue: .main)
        watch.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.reread() } }
        watch.resume()
        fileWatch = watch
    }

    /// The settings that only change how the tabs, the sidebar and the
    /// window look and sit, read again as init reads them, and set only
    /// where that differs, through their own didSet: what the switch does
    /// happens, and the value written back says what the line already said,
    /// so the next look finds nothing to do. Only these: privacy, security,
    /// passwords, extensions and anything that loosens a protection keep
    /// applying at the next launch, as before, and `bench` stays behind
    /// Bench.Consent (Drice, on #736, 26 Oct 2026). The folder holds every
    /// app's settings, and a change is often heard twice, the first time
    /// before it can be read; either costs a read and nothing more. A line
    /// taken out puts its default back and leaves no line, as launch leaves
    /// none; a choice or a width this build can't read is left as it is (see
    /// take). The switches that are off unless turned on are read through
    /// bool as launch reads them: any line, or none, is off, and that is
    /// written back.
    func reread() {
        take(\.look, "look", store.string(forKey: "look").flatMap(Look.init), or: .system)
        take(\.sidePosition, "sidebar.position", store.string(forKey: "sidebar.position").flatMap(SidebarPosition.init),
             or: .left)
        take(\.splitControls, store.bool(forKey: "split.controls"))
        take(\.paneToolbars, store.bool(forKey: "address.paneToolbars"))
        take(\.sideHides, store.bool(forKey: "sidebar.hides"))
        take(\.roomyTabs, "sidebar.roomy", store.object(forKey: "sidebar.roomy") as? Bool, or: true)
        take(\.sideWidth, "sidebar.width", (store.object(forKey: "sidebar.width") as? Double).map { CGFloat($0) }
            .flatMap { (Metrics.sideMin...Metrics.sideMax).contains($0) ? $0 : nil }, or: Metrics.side)
        take(\.sidePanelWidth, "sidepanel.width", (store.object(forKey: "sidepanel.width") as? Double).map { CGFloat($0) }
            .flatMap { Preferences.sidePanelWidths.contains($0) ? $0 : nil }, or: 380)
        take(\.cards, "layout.cards", store.object(forKey: "layout.cards") as? Bool, or: true)
        take(\.glass, store.bool(forKey: "window.glass"))
        take(\.glassPages, store.bool(forKey: "window.glass.pages"))
        take(\.glassGrain, "window.glass.grain", (store.object(forKey: "window.glass.grain") as? Double).map { min(1, max(0, $0)) }, or: 0.2)
        take(\.glassClear, "window.glass.clear", (store.object(forKey: "window.glass.clear") as? Double).map { min(1, max(0, $0)) }, or: 0.5)
        take(\.glassStyle, "window.glass.style", store.string(forKey: "window.glass.style").flatMap(GlassStyle.init), or: .frosted)
        take(\.glyph, "glyph", store.string(forKey: "glyph").flatMap(Glyph.init), or: .icons)
        take(\.tabsGive, "tabs.give", store.object(forKey: "tabs.give") as? Bool, or: true)
        take(\.instantMotion, store.bool(forKey: Motion.instantKey))
        take(\.showsTabShortcuts, store.bool(forKey: "tabs.shortcuts"))
        take(\.showsPullRequestStatus, store.bool(forKey: "tabs.pullRequestStatus"))
        take(\.alwaysShowsDownloads, store.bool(forKey: "downloads.button"))
    }

    /// The setting as its line reads, or `fallback` where there's no line,
    /// and still no line after didSet has run: launch writes none for a
    /// default, so a later build that changes the default finds it never
    /// touched. A line there that this build can't read (a choice a newer
    /// build added, a width past this one's limits, a typo) leaves the
    /// setting and the line as they are: launch falls back to the default for
    /// it, but written back the default would take that choice from the newer
    /// build as well.
    private func take<T: Equatable>(_ setting: ReferenceWritableKeyPath<Preferences, T>, _ key: String, _ read: T?,
                                    or fallback: T) {
        if let read { return take(setting, read) }
        guard store.object(forKey: key) == nil, self[keyPath: setting] != fallback else { return }
        self[keyPath: setting] = fallback
        store.removeObject(forKey: key)
    }

    private func take<T: Equatable>(_ setting: ReferenceWritableKeyPath<Preferences, T>, _ value: T) {
        if self[keyPath: setting] != value { self[keyPath: setting] = value }
    }

    /// WebKit's text checker takes its orders from the app's standard
    /// defaults — the real ones, not the test suite, because it is WebKit
    /// reading them and not us. Text replacement, smart quotes and smart
    /// dashes are Edit › Substitutions' (see Substitutions.swift).
    static func tellWebKit(autocorrect: Bool) {
        UserDefaults.standard.set(autocorrect, forKey: autocorrectKey)
    }

    static let autocorrectKey = "WebAutomaticSpellingCorrectionEnabled"

    /// Once WebKit has read the default it keeps its own copy, for every
    /// page of the app, and the only way to change it is its own toggle: a
    /// flip, not a value. It used to be flipped when the default disagreed
    /// with the choice, and that is what left autocorrect on when it was
    /// switched off: the default can change without WebKit reading it again,
    /// with no page view to flip, and from then on every flip went the wrong
    /// way while the menu's tick said otherwise. So the guess goes: the
    /// default is cleared, WebKit flips and writes back where it now stands,
    /// and flips once more if that isn't `on`. Any page view will do, since
    /// the switch is the app's; with none open, one made for the purpose and
    /// let go.
    static func switchWebKit(autocorrect on: Bool) {
        let defaults = UserDefaults.standard
        let toggle = NSSelectorFromString("toggleAutomaticSpellingCorrection:")
        let web: WKWebView = Web.pages.allObjects.first ?? WKWebView(frame: .zero)
        if web.responds(to: toggle) {
            defaults.removeObject(forKey: autocorrectKey)
            web.perform(toggle, with: nil)
            if let now = defaults.object(forKey: autocorrectKey) as? Bool, now != on {
                web.perform(toggle, with: nil)
            }
        }
        tellWebKit(autocorrect: on)
    }
}
