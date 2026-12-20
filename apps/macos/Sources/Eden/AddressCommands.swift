import EdenCore
import Foundation

// The address field doubles as the most basic kind of command line: a
// handful of words that mean "go here in the app" rather than "go here on
// the web". Only the whole word runs on Return, so a search that starts
// with one still searches; part of a word is just offered lower in the
// list. Always on, for everyone (#41).
//
// Every menu command (Shortcuts.swift's Command) is offered too, as in
// Arc's Command Bar, found by the words of its name, and every Settings
// page by its name: under what was typed, so Return still goes where it
// went, and run through the menu's own action.

@MainActor
enum AddressCommand: Equatable {
    case settings
    case newTab
    case newPrivateTab
    case newSpace
    case history
    case downloads
    case passwords
    /// A menu command, by its id in Command.all.
    case menu(String)
    /// A Settings page, opened on that page.
    case page(SettingsPanel.Page)
    /// The button's name is for the row. Its id picks the extension to press.
    case extensionButton(id: String, name: String)
    /// A tab group of this window's, opened at the tab you were last on in
    /// it; a space, gone to. Offered when what is typed names one, as Zen
    /// offers Open for its folders and spaces (FieldOffers.swift).
    case group(UUID)
    case space(UUID)
    /// The link on the clipboard, visited (Zen's Visit from clipboard): the
    /// copy it was offered for, by the pasteboard's change count, so a link
    /// copied since is never the one opened in its place.
    case copiedLink(change: Int)

    /// How a suggestion carries it (Suggestion.Command, in EdenCore): a name
    /// for each word, `menu:` and a menu command's id, `page:` and a
    /// Settings page's.
    var suggested: Suggestion.Command {
        switch self {
        case .settings: return .init("settings")
        case .newTab: return .init("newTab")
        case .newPrivateTab: return .init("newPrivateTab")
        case .newSpace: return .init("newSpace")
        case .history: return .init("history")
        case .downloads: return .init("downloads")
        case .passwords: return .init("passwords")
        case .menu(let id): return .init("menu:" + id)
        case .page(let page): return .init("page:" + page.rawValue)
        case .extensionButton(let id, let name): return .init("extension:\(id):\(name)")
        case .group(let id): return .init("group:" + id.uuidString)
        case .space(let id): return .init("space:" + id.uuidString)
        case .copiedLink(let change): return .init("copiedLink:\(change)")
        }
    }

    /// The command a suggestion carries, or nil for one this build doesn't
    /// know.
    init?(_ suggested: Suggestion.Command) {
        let id = suggested.id
        if id.hasPrefix("menu:") { self = .menu(String(id.dropFirst("menu:".count))); return }
        if id.hasPrefix("extension:") {
            let parts = id.dropFirst("extension:".count).split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty else { return nil }
            self = .extensionButton(id: String(parts[0]), name: String(parts[1]))
            return
        }
        if id.hasPrefix("page:") {
            guard let page = SettingsPanel.Page(rawValue: String(id.dropFirst("page:".count))) else { return nil }
            self = .page(page)
            return
        }
        if id.hasPrefix("group:") {
            guard let group = UUID(uuidString: String(id.dropFirst("group:".count))) else { return nil }
            self = .group(group)
            return
        }
        if id.hasPrefix("space:") {
            guard let space = UUID(uuidString: String(id.dropFirst("space:".count))) else { return nil }
            self = .space(space)
            return
        }
        if id.hasPrefix("copiedLink:") {
            guard let change = Int(id.dropFirst("copiedLink:".count)) else { return nil }
            self = .copiedLink(change: change)
            return
        }
        guard let word = AddressCommand.allCases.first(where: { $0.suggested == suggested }) else { return nil }
        self = word
    }

    /// The words, which run on Return when typed whole.
    static let allCases: [AddressCommand] = [
        .settings, .newTab, .newPrivateTab, .newSpace, .history, .downloads, .passwords,
    ]

    /// What you'd type to reach it. The first is what the list shows.
    var aliases: [String] {
        switch self {
        case .settings: return ["settings", "preferences"]
        case .newTab: return ["new tab"]
        case .newPrivateTab: return ["new private tab", "private tab"]
        case .newSpace: return ["new space"]
        case .history: return ["history"]
        case .downloads: return ["downloads"]
        case .passwords: return ["passwords"]
        case .menu(let id): return [Command.named(id)?.title ?? id]
        case .page(let page): return ["\(page.title) Settings"]
        case .extensionButton(_, let name): return ["Open \(name)"]
        // Never typed to: offered by name (FieldOffers.swift), and read as
        // what they do.
        case .group, .space: return ["open"]
        case .copiedLink: return ["visit from clipboard"]
        }
    }

    var title: String {
        switch self {
        case .menu, .page, .extensionButton: return aliases[0]
        default: return aliases[0].localizedCapitalized
        }
    }

    func title(for tab: Tab?) -> String {
        if case .menu(let id) = self, let command = Command.named(id) {
            return command.title(for: DevToolsPackages.shared.choice.inspector(for: tab))
        }
        return title
    }

    /// The menu command that does the same, whose key the row shows.
    var commandID: String? {
        switch self {
        case .settings: return "app.settings"
        case .newTab: return "file.newTab"
        case .newPrivateTab: return "file.newPrivateTab"
        case .history: return "history.show"
        case .downloads: return "history.downloads"
        case .passwords: return "app.passwords"
        case .menu(let id): return id
        case .newSpace, .page, .group, .space, .copiedLink, .extensionButton: return nil
        }
    }

    /// Its key as it stands, as the menu writes it: "⇧⌘N".
    var key: String? { commandID.flatMap { ShortcutStore.shared.key(for: $0)?.display } }

    /// Some only mean something once the feature behind them is even on.
    func available(in browser: Browser) -> Bool {
        switch self {
        case .newSpace: return browser.prefs.usesSpaces
        case .menu(let id): return Self.offers(id, in: browser)
        case .extensionButton(let id, _):
            guard #available(macOS 15.4, *) else { return false }
            return Extensions.shared.buttons(in: browser, icons: false).contains { $0.id == id && $0.enabled }
        case .page(let page): return page != .ai || AI.shipped
        default: return true
        }
    }

    func run(on browser: Browser) {
        switch self {
        case .settings: browser.tuning = true
        // ⌘T's field, as ⌘T raises it. A turn later: the field this was
        // typed in is put away after its command has run, and would take
        // the new one with it.
        case .newTab: Task { @MainActor in browser.launch() }
        case .newPrivateTab: browser.newShyTab()
        case .newSpace: browser.askForSpace()
        case .history: browser.recalling = true
        case .downloads: browser.showDownloads()
        case .passwords: browser.managing = true
        case .menu(let id): Command.named(id)?.run(browser)
        case .extensionButton(let id, _):
            if #available(macOS 15.4, *), available(in: browser) {
                Extensions.shared.press(id, in: browser)
            }
        case .group(let id): browser.openGroup(id)
        case .space(let id): browser.switchSpace(to: id)
        case .copiedLink(let change): browser.followCopiedLink(change)
        case .page(let page):
            browser.settingsPage = page
            browser.tuning = true
        }
    }

    /// Offer loaded buttons under the other rows. Even an exact name
    /// leaves Return to the search unless the row is picked.
    static func extensions(_ typed: String, in browser: Browser, limit: Int = 3) -> [AddressCommand] {
        guard #available(macOS 15.4, *) else { return [] }
        return extensions(typed, buttons: Extensions.shared.buttons(in: browser, icons: false), limit: limit)
    }

    @available(macOS 15.4, *)
    static func extensions(_ typed: String, buttons: @autoclosure () -> [Extensions.Button], limit: Int = 3) -> [AddressCommand] {
        let needle = typed.trimmingCharacters(in: .whitespaces).lowercased()
        guard needle.count >= 2, Address.url(from: needle) == nil else { return [] }
        let asked = needle.split(separator: " ")
        var first: [AddressCommand] = [], rest: [AddressCommand] = []
        for button in buttons() where button.enabled {
            let name = button.name.lowercased()
            let words = (name + " " + button.label.lowercased()).split(separator: " ")
            guard asked.allSatisfy({ typed in words.contains { $0.hasPrefix(typed) } }) else { continue }
            let found = AddressCommand.extensionButton(id: button.id, name: button.name)
            if name.hasPrefix(needle) { first.append(found) } else { rest.append(found) }
        }
        return Array((first + rest).prefix(limit))
    }

    /// The command whose words are all that was typed, if any. Only the
    /// whole thing: a command must not take a search from anyone, so
    /// "settings for gmail" or "sett" still searches.
    static func matching(_ typed: String, in browser: Browser) -> AddressCommand? {
        let needle = typed.trimmingCharacters(in: .whitespaces).lowercased()
        return allCases.first { $0.available(in: browser) && $0.aliases.contains(needle) }
    }

    /// A command that partly matches: "down", "dwn" or "downlaods" for
    /// Downloads. From three letters, and only offered, never run on Return.
    static func near(_ typed: String, in browser: Browser) -> AddressCommand? {
        let needle = typed.trimmingCharacters(in: .whitespaces).lowercased()
        guard needle.count >= 3, matching(needle, in: browser) == nil else { return nil }
        let letters = Array(needle.utf8)
        let available = allCases.filter { $0.available(in: browser) }
        // Closest match first, then the order above.
        let tests: [(String) -> Bool] = [
            { $0.hasPrefix(needle) || $0.split(separator: " ").contains { $0.hasPrefix(needle) } },
            { $0.split(separator: " ").contains { Fuzzy.abbreviates(needle, $0) } },
            { Fuzzy.nearly(letters, in: $0) },
        ]
        for test in tests {
            if let found = available.first(where: { $0.aliases.contains(where: test) }) { return found }
        }
        return nil
    }

    /// Menu commands that make no sense from the field: it is already open,
    /// there is nothing found to step through, or the key must be held.
    private static let unoffered: Set<String> = [
        "file.openAddress", "edit.findNext", "edit.findPrevious", Command.recentTabs,
    ]
    /// Those the menu greys out without a web page in front.
    private static let needsPage: Set<String> = [
        "file.share", "file.savePage", "file.exportPDF", "file.print", "edit.copyCleanLink", "view.reader",
        "view.inspector", "view.console", "view.inspect",
        "view.summarize", "view.ask", "tabs.duplicate", "tabs.copyAddress", "tabs.copyMarkdown", "tabs.pinRow",
    ]
    /// More words for a few, the ones other browsers use.
    private static let alsoCalled: [String: String] = [
        "view.reader": "reader view", "tabs.mute": "mute", "view.float": "picture in picture pip",
        "view.inspector": Command.inspectorNames, "view.hide": "zapper",
        "view.style": "boost css", "view.developerMode": "dev localhost cache inspector",
        // Pins are where pages are kept (#6): "bookmark" finds ⌘D.
        "tabs.pinRow": "bookmark this page",
    ]

    /// A menu command, offered only where the menu has it, and enabled.
    private static func offers(_ id: String, in browser: Browser) -> Bool {
        guard let command = Command.named(id), !unoffered.contains(id) else { return false }
        let prefs = browser.prefs
        if command.section == .spaces, !prefs.usesSpaces { return false }
        if Command.split.contains(id) {
            guard prefs.splitView else { return false }
            if id != "tabs.split", browser.activeSplit == nil { return false }
        }
        if Command.ai.contains(id), !prefs.ai { return false }
        if Command.dusk.contains(id), !prefs.darkensPages { return false }
        if Command.archive.contains(id), prefs.tabLife == .never { return false }
        if Command.capture.contains(id), !prefs.capturesPages { return false }
        if Command.styles.contains(id), !browser.canEditSiteStyle { return false }
        if id == "view.developerMode" { return browser.canToggleDeveloperMode }
        if id == "view.sitePanel", !prefs.sitesInPanel { return false }
        if id == "view.foldGroups", !browser.canFoldAllGroups { return false }
        if id == "view.unfoldGroups", !browser.canUnfoldAllGroups { return false }
        if id == "view.alwaysOnTop", browser.fullScreen { return false }
        if id == "tabs.closeAbove" { return browser.active.map { !browser.tabsAbove($0).isEmpty } ?? false }
        if id == "tabs.closeBelow" { return browser.active.map { !browser.tabsBelow($0).isEmpty } ?? false }
        if needsPage.contains(id), browser.active?.isWeb != true { return false }
        return true
    }

    /// Menu commands and Settings pages every typed word begins a word of,
    /// in any order: "priv tab" for New Private Tab, "hide el" for Hide
    /// Elements…, "appear" for Appearance Settings. Those whose name starts
    /// with what was typed first, then the menus' order; never a command
    /// one of the words above already stands for. From three letters, and
    /// never for an address.
    static func listed(_ typed: String, in browser: Browser, limit: Int = 4) -> [AddressCommand] {
        let needle = typed.trimmingCharacters(in: .whitespaces).lowercased()
        guard needle.count >= 3, Address.url(from: needle) == nil else { return [] }
        let asked = needle.split(separator: " ")
        let taken = Set([matching(needle, in: browser), near(needle, in: browser)].compactMap { $0?.commandID })
        let candidates = Command.all.map { AddressCommand.menu($0.id) }
            + SettingsPanel.Page.allCases.map { AddressCommand.page($0) }
        let active = browser.active
        var first: [AddressCommand] = [], rest: [AddressCommand] = []
        for candidate in candidates {
            if let id = candidate.commandID, taken.contains(id) { continue }
            let name = candidate.title(for: active).lowercased().replacingOccurrences(of: "…", with: "")
            let extra = candidate.commandID.flatMap { alsoCalled[$0] } ?? ""
            let words = (name + " " + extra).split(separator: " ")
            guard asked.allSatisfy({ typed in words.contains { $0.hasPrefix(typed) } }),
                  candidate.available(in: browser) else { continue }
            if name.hasPrefix(needle) { first.append(candidate) } else { rest.append(candidate) }
        }
        return Array((first + rest).prefix(limit))
    }
}

extension Suggestion {
    /// A command's row. A command goes nowhere, but the field still needs
    /// *a* URL to carry; `take` and `submit` read the kind first and never
    /// follow this one.
    @MainActor
    static func command(_ command: AddressCommand, for tab: Tab? = nil) -> Suggestion {
        Suggestion(key: command.title(for: tab), title: "", url: URL(string: "about:blank")!, kind: .command(command.suggested))
    }

    /// The command this row runs, when it is a command's.
    @MainActor
    var command: AddressCommand? {
        guard case .command(let suggested) = kind else { return nil }
        return AddressCommand(suggested)
    }
}
