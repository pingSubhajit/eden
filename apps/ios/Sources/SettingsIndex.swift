import EdenCore
import Foundation

/// Every row lives in one place. The index and search both draw these
/// exact controls, including the actions that open a separate page.
enum PhoneSetting: String, CaseIterable {
    case defaultBrowser, sync, handoff, downloads
    case theme, darkPages, reload, collapse
    case placement, lifetime, lock, close
    case engine, suggestions, shortcuts, swipe, size, desktop, twins
    case spaces, profiles, manageSpaces, pins, external
    case blocks, exceptions, filters, camera, microphone, data, history, cookies, pictures
    case welcome, version, privacy, report
}

struct SettingLine: Identifiable {
    let id: PhoneSetting
    let icon: String
    let title: String
    let detail: String
    let more: String?
    let keywords: String

    init(_ id: PhoneSetting, _ icon: String, _ title: String, _ detail: String,
         more: String? = nil, keywords: String = "") {
        self.id = id
        self.icon = icon
        self.title = title
        self.detail = detail
        self.more = more
        self.keywords = keywords
    }
}

struct SettingGroup: Identifiable {
    let page: SettingsPage
    let title: String
    let rows: [SettingLine]
    var id: String { title }

    init(_ page: SettingsPage, _ title: String, _ rows: [SettingLine]) {
        self.page = page
        self.title = title
        self.rows = rows
    }

    static let sections: [(page: SettingsPage, subtitle: String)] = [
        (.general, "Default browser, iCloud, downloads"),
        (.appearance, "Light and dark, address bar"),
        (.tabs, "New tabs, time limits, private tabs"),
        (.browsing, "Search, gestures, reading"),
        (.spaces, "Profiles, pinned pages, opening links"),
        (.privacy, "Blocking, permissions, website data"),
        (.about, "Welcome, version, help")
    ]

    static func groups(on page: SettingsPage?, matching query: String) -> [SettingGroup] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return all.compactMap { group in
            guard page == nil || group.page == page else { return nil }
            guard !words.isEmpty else { return group }
            let rows = group.rows.filter { line in
                SettingsPage.matches(words, in: [line.title, line.detail, line.more ?? "", line.keywords,
                                                 group.page.title, group.title])
            }
            return rows.isEmpty ? nil : SettingGroup(group.page, group.title, rows)
        }
    }

    private static let device = DeviceTabs.Kind.here.name
    private static let unlocking = Unlocking.here

    static let all = [
        SettingGroup(.general, "Your browser", [
            .init(.defaultBrowser, "globe", "Default browser", "This build can’t be set as default. View iOS defaults."),
            .init(.downloads, "arrow.down.circle", "Downloads", "Choose a folder on this \(device).", keywords: "save files location")
        ]),
        SettingGroup(.general, "Across devices", [
            .init(.sync, "icloud", "Sync with iCloud", "Keep tabs, pins, history and settings together.",
                  more: "Your devices use your private iCloud database. Private tabs, passwords and cookies stay out.", keywords: "status"),
            .init(.handoff, "iphone.and.arrow.forward", "Handoff", "Offer the current page to your other devices.",
                  more: "Handoff shares the page title and address through Apple. Private pages are never offered. You can still receive pages when this is off.")
        ]),
        SettingGroup(.appearance, "Light and dark", [
            .init(.theme, "circle.lefthalf.filled", "Appearance", "Choose how Eden looks.", keywords: "system theme light dark"),
            .init(.darkPages, "moon", "Dark websites", "Turn light pages dark.",
                  more: "Eden adjusts light backgrounds and text after the page loads. Some pages may look different.")
        ]),
        SettingGroup(.appearance, "Address bar", [
            .init(.reload, "arrow.clockwise", "Show reload button", "Stop stays visible while a page loads.", keywords: "refresh"),
            .init(.collapse, "arrow.down.to.line", "Collapse on scroll", "Make room as you read.", keywords: "hide toolbar")
        ]),
        SettingGroup(.tabs, "Open tabs", [
            .init(.placement, "plus.square", "New tabs", "Where a new page goes.", keywords: "position next end"),
            .init(.lifetime, "clock", "Close inactive tabs", "When you return to Eden.",
                  more: "Keeps pins, groups, private tabs and the selected tab in each space. Tabs playing media stay open.", keywords: "automatically day week month")
        ]),
        SettingGroup(.tabs, "Private tabs", [
            .init(.lock, unlocking.symbol, "Lock with \(unlocking.name)", "Unlock on return if you have private tabs.",
                  more: "Locks Eden while private tabs are open. You can \(unlocking.otherwise) instead." + (DeviceTabs.Kind.here == .ipad
                    ? " Going Home doesn’t lock a window smaller than the screen. It locks once left alone for two minutes." : ""), keywords: "authentication passcode"),
            .init(.close, "eye.slash", "Close on exit", "Close private tabs when Eden goes into the background.",
                  more: "This also removes their downloads. Closing and locking are separate choices. Turning one on turns the other off.")
        ]),
        SettingGroup(.browsing, "Searching", [
            .init(.engine, "magnifyingglass", "Search engine", "Choose or add an engine.", keywords: "custom google duckduckgo bing ecosia kagi qwant brave startpage"),
            .init(.suggestions, "text.magnifyingglass", "Search suggestions", "Send search words to your engine as you type.",
                  more: "This choice syncs through iCloud. Private tabs and custom engines skip suggestions. Local results still work when this is off.", keywords: "autocomplete"),
            .init(.shortcuts, "at", "Site search shortcuts", "Choose which sites to offer.")
        ]),
        SettingGroup(.browsing, "Pages", [
            .init(.swipe, "hand.draw", "Swipe anywhere", "Go back or forward with a sideways swipe.", keywords: "navigation"),
            .init(.size, "textformat.size", "Default text size", "Sites can have their own size.", keywords: "zoom font"),
            .init(.desktop, "desktopcomputer", "Request desktop sites", "Use the desktop layout on the next load.", keywords: "mobile websites")
        ]),
        SettingGroup(.browsing, "Reading mode", [
            .init(.twins, "doc.plaintext", "Prefer Markdown", "Ask for the site’s own article first.",
                  more: "If the site has no Markdown copy, Eden builds the article from the page.", keywords: "reader")
        ]),
        SettingGroup(.spaces, "Spaces", [
            .init(.spaces, "square.stack", "Spaces", "Keep separate tabs and sign-ins.",
                  more: "A space can share its profile’s sign-ins or keep its own. Turning Spaces off returns to the home space and keeps your other spaces."),
            .init(.manageSpaces, "rectangle.3.group", "Manage spaces", "Create, edit or reorder spaces."),
            .init(.profiles, "person.2", "Profiles", "Separate spaces, sign-ins, history and bookmarks.", keywords: "account switch new profile"),
            .init(.external, "link", "External links", "Where to open links from other apps.", keywords: "default space")
        ]),
        SettingGroup(.spaces, "Pinned pages", [
            .init(.pins, "pin", "Manage pins", "Edit rows, tiles and folders.", keywords: "square pinned tabs")
        ]),
        SettingGroup(.privacy, "Protection", [
            .init(.blocks, "hand.raised", "Block ads and trackers", "Stop requests before they load.", keywords: "shield advertising"),
            .init(.exceptions, "checkmark.shield", "Blocking exceptions", "Sites allowed to load ads and trackers."),
            .init(.filters, "line.3.horizontal.decrease", "Custom filters", "Add rules and subscribe to filter lists on this \(device).",
                  keywords: "adblock ads trackers shield subscriptions easylist")
        ]),
        SettingGroup(.privacy, "Permissions", [
            .init(.camera, "camera", "Camera", "When a site requests video."),
            .init(.microphone, "mic", "Microphone", "When a site requests audio.")
        ]),
        SettingGroup(.privacy, "Browsing data", [
            .init(.data, "externaldrive", "Website data", "Remove stored data for one site.", keywords: "manage cookies storage"),
            .init(.history, "clock.arrow.circlepath", "Clear history", "Choose how far back to clear.", keywords: "delete hour today week"),
            .init(.cookies, "trash", "Clear cookies and cache", "Sign out of sites in this space.", keywords: "files delete data")
        ]),
        SettingGroup(.privacy, "Tab previews", [
            .init(.pictures, "photo.on.rectangle", "Sync tab previews", "Share page images through iCloud.",
                  more: "Applies to Continue and Last closed on this \(device). Your list of tabs still syncs. Local previews stay available.", keywords: "pictures screenshots")
        ]),
        SettingGroup(.about, "Eden", [
            .init(.welcome, "door.left.hand.open", "Welcome to Eden", "Go through setup again without closing your tabs.", keywords: "onboarding replay tour"),
            .init(.version, "info.circle", "Version", "Installed on this \(device).", keywords: "build number")
        ]),
        SettingGroup(.about, "Support", [
            .init(.privacy, "lock.shield", "Privacy information", "How Eden handles your data."),
            .init(.report, "bubble.left", "Report an issue", "Open the issue form on GitHub.", keywords: "feedback bugs help")
        ])
    ]
}
