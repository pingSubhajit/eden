import EdenCore
import SwiftUI
import UIKit

/// Rebuild the actions at selection time. The tab under a draft, a group
/// or even the clipboard can have changed since the row was drawn.
enum FieldCommands {
    struct Action {
        let row: Suggestion
        let run: (Typing) -> Void
    }

    static func actions(_ text: String, in browser: Browser, sidebar: Bool) -> [Action] {
        let needle = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard needle.count >= 2, Address.url(from: needle) == nil else { return [] }
        let shy = browser.active?.isPrivate == true
        let spaces = browser.settings.usesSpaces && !shy
        var actions: [Action] = []
        func add(_ id: String, _ name: String, _ shortcut: String? = nil, badge: String? = nil,
                 run: @escaping (Typing) -> Void) {
            var row = Suggestion(key: name, title: "", url: URL(fileURLWithPath: "/"), kind: .command(.init(id)))
            row.shortcut = shortcut
            row.badge = badge
            actions.append(Action(row: row, run: run))
        }

        let commands = FieldCommand.allCases.filter { $0 != .passwords && ($0 != .newSpace || spaces) }
        let exact = FieldCommand.match(needle, available: commands, partial: false)
        let near = FieldCommand.match(needle, available: commands, partial: true)
        let words = needle.split(whereSeparator: \.isWhitespace)
        func matches(_ title: String) -> Bool {
            let parts = title.lowercased().split(whereSeparator: \.isWhitespace)
            return needle.count >= 3 && words.allSatisfy { word in parts.contains { $0.hasPrefix(word) } }
        }
        let ordered = [exact ?? near].compactMap { $0 } + commands.filter { $0 != exact && $0 != near }
        for command in ordered where command == exact || command == near || command.aliases.contains(where: matches) {
            let title = command.aliases[0].localizedCapitalized
            switch command {
            case .history:
                add(command.rawValue, title, "⌘Y") { _ in browser.showHistory() }
            case .settings:
                add(command.rawValue, title, "⌘,") { $0.requestedSheet = .settings }
            case .downloads:
                add(command.rawValue, title, "⇧⌘J") { $0.requestedSheet = .downloads }
            case .newSpace:
                add(command.rawValue, title) { $0.requestedSheet = .newSpace }
            case .newTab, .newPrivateTab:
                add(command.rawValue, title, command == .newTab ? "⌘T" : "⇧⌘N") { typing in
                    typing.start(over: browser.newTab(private: shy || command == .newPrivateTab))
                }
            case .passwords: break
            }
        }
        let sidebarTitle = browser.settings.phone.columnHidden ? "Show Sidebar" : "Hide Sidebar"
        if sidebar, matches(sidebarTitle) {
            add("sidebar", sidebarTitle, "⌘S") { $0.sidebarAction = .toggle }
        }
        if matches("Clear History") {
            add("clear", "Clear History…") { $0.requestedSheet = .detail(.history) }
        }
        if matches("Reopen Closed Tab"), !shy, browser.canReopenClosedTab || browser.toasts.current?.action?.identifier == "reopen-tab" {
            add("reopen", "Reopen Closed Tab", "⇧⌘T") { _ in browser.reopenLast() }
        }
        for section in SettingGroup.sections where matches(section.page.title + " Settings") {
            let page = section.page
            add("page:" + page.rawValue, page.title + " Settings") { $0.requestedSheet = .section(page) }
        }
        if let tab = browser.underDraft ?? browser.active, tab.isPrivate == shy, tab.url != nil {
            let page = PageActions(browser: browser, tab: tab, show: { _ in })
            let keys: [PageAction: String] = [.back: "⌘[", .forward: "⌘]", .copyLink: "⇧⌘C", .reload: "⌘R",
                                               .pin: "⌘D", .find: "⌘F", .reading: "⇧⌘R", .closeTab: "⌘W"]
            let unpin = "Unpin \(browser.pinKind(tab))"
            if page.pinned, matches(unpin) {
                let pins = browser.shownPins(with: tab)
                // Its id says which, so one picked after they changed is none.
                add("unpin:" + pins.map { "\($0.id) \($0.shared)" }.joined(separator: ","), unpin, "⌘D") { _ in
                    browser.select(tab)
                    browser.unpin(pins)
                }
            }
            for (step, name, key) in [(1, "Next Tab", "⇧⌘]"), (-1, "Previous Tab", "⇧⌘[")] where matches(name) {
                add("step:\(step)", name, key) { _ in
                    browser.select(tab)
                    browser.stepTab(step, privateRoom: shy)
                }
            }
            if let url = page.page {
                if matches("Duplicate Tab") {
                    add("duplicate:\(tab.id)", "Duplicate Tab") { _ in
                        browser.select(tab)
                        browser.newTab(url: url, private: tab.isPrivate, select: false, after: tab)
                    }
                }
                if let muted = tab.mediaMuted {
                    let title = muted ? "Unmute Tab" : "Mute Tab"
                    if matches(title) {
                        add("mute:\(tab.id)", title, "⇧⌘M") { _ in browser.select(tab); tab.toggleMuted() }
                    }
                }
                if tab.pin == nil {
                    if sidebar, matches("Rename Tab") {
                        add("rename:\(tab.id)", "Rename Tab…") { browser.select(tab); $0.sidebarAction = .rename(tab.id) }
                    }
                    if sidebar, !shy, matches("New Group") {
                        add("newgroup:\(tab.id)", "New Group…") { browser.select(tab); $0.sidebarAction = .group(tab.id) }
                    }
                    for action in browser.neighbourActions(for: tab) where matches(action.title) {
                        add("neighbour:\(tab.id):\(action.title)", action.title) { _ in
                            browser.select(tab)
                            action.perform()
                        }
                    }
                }
            }
            let items = PageActions.address + PageActions.tiles + page.tools + [.closeTab]
            for item in items where page.isEnabled(item) {
                let title = item == .reload && tab.isLoading ? "Stop Loading" : page.title(item)
                guard matches(title) else { continue }
                if item == .pin && page.pinned { continue }
                add("action:\(tab.id):" + page.identifier(item), title, keys[item]) { typing in
                    browser.select(tab)
                    PageActions(browser: browser, tab: tab) { typing.requestedSheet = $0 }.perform(item)
                }
            }
        }
        if !shy {
            let tabs = browser.spaceTabs.filter { !$0.putAway }.sorted { $0.lastUsed > $1.lastUsed }
            var seen = Set<UUID>()
            for tab in tabs {
                guard let group = tab.group, seen.insert(group.id).inserted, group.name.lowercased().contains(needle) else { continue }
                add("group:\(group.id)", group.name, badge: "Tab Group") { _ in
                    browser.fold(group: group.id, false)
                    browser.pick(tab)
                }
            }
            if spaces {
                for space in browser.spaces where space.id != browser.spaceID && space.name.lowercased().contains(needle) {
                    add("space:\(space.id)", space.name, badge: "Space") { _ in browser.enter(space.id) }
                }
            }
        }
        return actions
    }

    static func exact(_ text: String, row: Suggestion) -> Bool {
        guard case .command(let id) = row.kind, let word = FieldCommand(rawValue: id.id) else { return false }
        return word.aliases.contains(text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
}
